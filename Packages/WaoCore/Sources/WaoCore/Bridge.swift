import Foundation

/// The transcription language. The keyboard always asks for `.thaiEnglishMix`; the app's test panel can pick either.
public enum Language: String, Codable, Sendable, CaseIterable {
    case thai = "th-TH"
    case thaiEnglishMix = "th-mix"

    public var promptIndex: Int64 {
        switch self {
        case .thai: 32
        case .thaiEnglishMix: 63
        }
    }
}

/// Written only by the keyboard, to `command.json`.
public struct Command: Codable, Equatable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
        case start(Language)
        case stop
        case cancel
    }

    public let id: UUID
    public let kind: Kind
    public let issuedAt: Date

    public init(id: UUID = UUID(), kind: Kind, issuedAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.issuedAt = issuedAt
    }
}

/// A live preview of the utterance so far. `clipped` means only its end was transcribed, so the text
/// should be shown after a leading "…" rather than as the whole utterance.
public struct Heard: Codable, Equatable, Sendable {
    public let text: String
    public let clipped: Bool

    public init(text: String, clipped: Bool) {
        self.text = text
        self.clipped = clipped
    }
}

/// Written only by the app's `DictationSession`, to `state.json`.
/// The `id` of listening, transcribing, done and failed is the id of the start command.
public enum SessionState: Codable, Equatable, Sendable {
    case off
    case idle(expiresAt: Date)
    case listening(id: UUID, language: Language, heard: Heard?)
    case transcribing(id: UUID)
    case done(id: UUID, text: String)
    case failed(id: UUID, reason: String)
}

public enum BridgeError: Error, Equatable {
    case malformed(file: String, detail: String)
    case noAppGroup
}

/// One time the keyboard had to send the user to the app, because no session was there to take a recording.
public struct Trip: Codable, Equatable, Sendable {
    public enum Reason: String, Codable, Sendable {
        /// The app had closed the session.
        case off
        /// The state said the session was still open, but its time had run out.
        case expired
        /// The state said the session was open, but the app never answered the start: it had died.
        case noAnswer
    }

    public let at: Date
    public let reason: Reason

    public init(at: Date, reason: Reason) {
        self.at = at
        self.reason = reason
    }
}

/// Darwin notifications carry no payload; the receiver re-reads the file the sender owns.
public enum BridgeSignal: String, Sendable {
    case command = "com.peerasak.wao.command"
    case state = "com.peerasak.wao.state"

    public func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(rawValue as CFString), nil, nil, true)
    }
}

/// The shared App Group directory. Each file has exactly one writer:
/// the keyboard owns `command.json` and `trips.jsonl`; the app owns `state.json` and `level`.
public struct Bridge: Sendable {
    public static let appGroup = "group.com.peerasak.wao"

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static func shared() throws -> Bridge {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw BridgeError.noAppGroup
        }
        return Bridge(directory: url)
    }

    var commandURL: URL { directory.appendingPathComponent("command.json") }
    var stateURL: URL { directory.appendingPathComponent("state.json") }
    var levelURL: URL { directory.appendingPathComponent("level") }
    var tripsURL: URL { directory.appendingPathComponent("trips.jsonl") }

    public func write(_ command: Command) throws {
        try Self.encoder.encode(command).write(to: commandURL, options: .atomic)
    }

    /// `nil` when the keyboard has never written a command.
    public func readCommand() throws -> Command? {
        guard let data = try? Data(contentsOf: commandURL) else { return nil }
        return try Self.parse(Command.self, from: data, file: "command.json")
    }

    public func write(_ state: SessionState) throws {
        try Self.encoder.encode(state).write(to: stateURL, options: .atomic)
    }

    /// `.off` when the app has never written a state.
    public func readState() throws -> SessionState {
        guard let data = try? Data(contentsOf: stateURL) else { return .off }
        return try Self.parse(SessionState.self, from: data, file: "state.json")
    }

    public func writeLevel(_ level: Float) {
        var value = level
        try? Data(bytes: &value, count: MemoryLayout<Float>.size).write(to: levelURL)
    }

    public func readLevel() -> Float {
        guard let data = try? Data(contentsOf: levelURL), data.count == MemoryLayout<Float>.size else { return 0 }
        return data.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
    }

    /// Appends one JSON line. The log keeps its newest `keepTrips` lines.
    public func append(_ trip: Trip) throws {
        let lines = (try? String(contentsOf: tripsURL, encoding: .utf8))?.split(separator: "\n").suffix(Self.keepTrips - 1) ?? []
        let line = String(decoding: try Self.encoder.encode(trip), as: UTF8.self)
        try (lines + [Substring(line)]).joined(separator: "\n").write(to: tripsURL, atomically: true, encoding: .utf8)
    }

    /// Lines that do not parse are skipped: the log is a count, not a record anything depends on.
    public func readTrips() -> [Trip] {
        guard let text = try? String(contentsOf: tripsURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? Self.decoder.decode(Trip.self, from: Data($0.utf8)) }
    }

    public static let keepTrips = 500

    public static func parse<T: Decodable>(_ type: T.Type, from data: Data, file: String) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw BridgeError.malformed(file: file, detail: String(describing: error))
        }
    }

    static let encoder = JSONEncoder()
    static let decoder = JSONDecoder()
}

/// Calls `handler` on the main thread whenever `signal` is posted by any process.
public final class DarwinObserver {
    private let name: CFString
    private let handler: () -> Void

    public init(_ signal: BridgeSignal, handler: @escaping () -> Void) {
        self.name = signal.rawValue as CFString
        self.handler = handler
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<DarwinObserver>.fromOpaque(observer).takeUnretainedValue().handler()
            },
            name, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
            CFNotificationName(name), nil)
    }
}
