import Foundation

/// An input device as the Mac names it. `id` is its CoreAudio UID, which stays the same across reconnects and restarts.
public struct Microphone: Codable, Hashable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// The Mac's microphones in the user's order of preference: dictation records from the first one that is connected.
/// The system default is one entry among them and always counts as connected, so nothing below it is used until the
/// user moves a device above it.
public struct MicrophoneOrder: Equatable, Sendable {
    public enum Entry: Hashable, Sendable {
        case systemDefault
        case device(Microphone)

        public var microphone: Microphone? {
            if case .device(let microphone) = self { microphone } else { nil }
        }
    }

    /// Always exactly one `.systemDefault`, and each device once.
    public private(set) var entries: [Entry]

    public init(entries: [Entry] = [.systemDefault]) {
        var seen = Set<String>()
        var hasDefault = false
        self.entries = entries.filter { entry in
            switch entry {
            case .systemDefault:
                defer { hasDefault = true }
                return !hasDefault
            case .device(let microphone):
                return seen.insert(microphone.id).inserted
            }
        }
        if !hasDefault { self.entries.insert(.systemDefault, at: 0) }
    }

    /// Adds devices never seen before at the end, so a newly plugged-in one never takes over, and keeps the names of
    /// known ones current.
    public mutating func remember(_ connected: [Microphone]) {
        for microphone in connected {
            if let index = entries.firstIndex(where: { $0.microphone?.id == microphone.id }) {
                entries[index] = .device(microphone)
            } else {
                entries.append(.device(microphone))
            }
        }
    }

    /// Moves entries the way SwiftUI's `onMove` reports a drag: `offset` is an index in the list before the move.
    public mutating func move(fromOffsets source: IndexSet, toOffset offset: Int) {
        let moving = source.filter(entries.indices.contains).map { entries[$0] }
        let before = source.filter { $0 < offset }.count
        for index in source.sorted(by: >) where entries.indices.contains(index) {
            entries.remove(at: index)
        }
        entries.insert(contentsOf: moving, at: min(max(offset - before, 0), entries.count))
    }

    public mutating func moveUp(at index: Int) {
        guard index > 0, index < entries.count else { return }
        entries.swapAt(index, index - 1)
    }

    public mutating func moveDown(at index: Int) {
        guard index >= 0, index < entries.count - 1 else { return }
        entries.swapAt(index, index + 1)
    }

    /// Drops a remembered device. The system default stays.
    public mutating func forget(id: String) {
        entries.removeAll { $0.microphone?.id == id }
    }

    /// The entry to record from: the first that is the system default or whose device is connected.
    public func choice(connected: Set<String>) -> Entry {
        entries.first { entry in
            guard let microphone = entry.microphone else { return true }
            return connected.contains(microphone.id)
        } ?? .systemDefault
    }
}

/// Stored as a list with `null` for the system default. Decoding goes through `init(entries:)`, so a hand-edited or
/// damaged list still holds exactly one system default.
extension MicrophoneOrder: Codable {
    public init(from decoder: Decoder) throws {
        let list = try decoder.singleValueContainer().decode([Microphone?].self)
        self.init(entries: list.map { $0.map(Entry.device) ?? .systemDefault })
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(entries.map(\.microphone))
    }
}
