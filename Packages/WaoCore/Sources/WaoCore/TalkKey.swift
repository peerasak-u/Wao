import Foundation

/// How the Mac's talk key starts and stops a recording.
public enum TalkActivation: String, CaseIterable, Codable, Sendable {
    /// A short tap latches the recording on and the next press stops it; a long hold stops on release.
    case holdOrToggle
    /// Records while the key is down.
    case pushToTalk
    /// Each press starts or stops.
    case toggle

    public static let standard = TalkActivation.holdOrToggle
}

/// The two global keys. Which of them polishes depends on `TalkKeyMachine.polishOnMainKey`.
public enum TalkKey: CaseIterable, Hashable, Sendable {
    case main
    case second

    public var other: TalkKey {
        switch self {
        case .main: .second
        case .second: .main
        }
    }
}

public enum TalkInput: Equatable, Sendable {
    case keyDown(TalkKey, at: Date)
    case keyUp(TalkKey, at: Date)
    /// Another key went down while this one was: it was part of a shortcut, such as fn ←, not a press to speak.
    case pressedWithOtherKey(TalkKey)
    /// The microphone opened. One can take seconds, during which the release waits; a hold is timed from here.
    case recordingStarted(at: Date)
    /// A tap from outside the keyboard (the menu, `waomac://toggle`): starts or stops whatever the activation.
    /// Never polishes.
    case toggle
    /// Esc: discards a recording, skips polishing.
    case cancel
    /// The final transcription ended. Empty when nothing was heard or it failed; the app has shown why.
    case transcriptionFinished(text: String)
    /// The polisher answered. Ignored unless the machine is still waiting for it.
    case polishFinished(PolishOutcome)
}

public enum TalkEffect: Equatable, Sendable {
    case startRecording
    case stopAndTranscribe
    case discardRecording
    case startPolishing(raw: String)
    case cancelPolishing
    case deliver(String, notice: PolishNotice?)
}

/// The talk keys' transitions. The app feeds it key events and results and applies the effects; it holds no other
/// state. Each `stopAndTranscribe` is followed by at most one `deliver`, and nothing records again until it has
/// come (or the transcription found no text), so an answer that arrives after Esc can never paste twice.
public struct TalkKeyMachine: Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        /// Recording, with `key` still down since that time.
        case held(since: Date, key: TalkKey, polish: Bool)
        /// Recording, with the key up; the next press stops.
        case latched(polish: Bool)
        case transcribing(polish: Bool)
        case polishing(raw: String)
    }

    public var activation: TalkActivation
    /// เรียบเรียงทุกครั้ง: the main key polishes and the second key pastes as heard.
    public var polishOnMainKey: Bool
    /// In `holdOrToggle`, a press released sooner than this is a tap.
    public let holdThreshold: TimeInterval
    public private(set) var phase: Phase = .idle

    public init(activation: TalkActivation = .standard, polishOnMainKey: Bool = false, holdThreshold: TimeInterval = 0.3) {
        self.activation = activation
        self.polishOnMainKey = polishOnMainKey
        self.holdThreshold = holdThreshold
    }

    public var isRecording: Bool {
        switch phase {
        case .held, .latched: true
        case .idle, .transcribing, .polishing: false
        }
    }

    public var willPolish: Bool {
        switch phase {
        case .held(_, _, let polish), .latched(let polish), .transcribing(let polish): polish
        case .polishing: true
        case .idle: false
        }
    }

    /// Esc belongs to the app only while it means something: discarding a recording or skipping the polisher.
    public var wantsEscape: Bool {
        switch phase {
        case .held, .latched, .polishing: true
        case .transcribing(let polish): polish
        case .idle: false
        }
    }

    public mutating func handle(_ input: TalkInput) -> [TalkEffect] {
        switch (phase, input) {
        case (.idle, .keyDown(let key, let at)):
            phase = activation == .toggle ? .latched(polish: polishes(key)) : .held(since: at, key: key, polish: polishes(key))
            return [.startRecording]
        case (.idle, .toggle):
            phase = .latched(polish: false)
            return [.startRecording]

        // A key held down repeats its key-down; the other key pressed meanwhile can only ask to polish.
        case (.held(let since, let held, let polish), .keyDown(let key, _)):
            phase = .held(since: since, key: held, polish: polish || polishes(key))
            return []
        case (.held(_, let key, let polish), .recordingStarted(let at)):
            phase = .held(since: at, key: key, polish: polish)
            return []
        case (.held(let since, let held, let polish), .keyUp(let key, let at)) where key == held:
            if activation == .holdOrToggle, at.timeIntervalSince(since) < holdThreshold {
                phase = .latched(polish: polish)
                return []
            }
            phase = .transcribing(polish: polish)
            return [.stopAndTranscribe]

        case (.latched(let polish), .keyDown(let key, _)):
            phase = .transcribing(polish: polish || polishes(key))
            return [.stopAndTranscribe]
        case (.held(_, _, let polish), .toggle), (.latched(let polish), .toggle):
            phase = .transcribing(polish: polish)
            return [.stopAndTranscribe]

        case (.held, .cancel), (.latched, .cancel):
            phase = .idle
            return [.discardRecording]
        case (.held(_, let held, _), .pressedWithOtherKey(let key)) where key == held:
            phase = .idle
            return [.discardRecording]
        // A toggle latches on the press, which may still be down.
        case (.latched, .pressedWithOtherKey) where activation == .toggle:
            phase = .idle
            return [.discardRecording]

        // Esc before the polisher starts means the same as during it: paste what was heard.
        case (.transcribing(true), .cancel):
            phase = .transcribing(polish: false)
            return []
        case (.transcribing(let polish), .transcriptionFinished(let text)):
            if text.isEmpty {
                phase = .idle
                return []
            }
            if polish {
                phase = .polishing(raw: text)
                return [.startPolishing(raw: text)]
            }
            phase = .idle
            return [.deliver(text, notice: nil)]

        case (.polishing(let raw), .cancel):
            phase = .idle
            return [.cancelPolishing, .deliver(raw, notice: nil)]
        case (.polishing(let raw), .polishFinished(let outcome)):
            phase = .idle
            return [.deliver(outcome.text(raw: raw), notice: outcome.notice)]

        // A release after the press that latched or stopped, the other key's release, anything while transcribing
        // or polishing, and an answer that comes after Esc.
        default:
            return []
        }
    }

    private func polishes(_ key: TalkKey) -> Bool {
        (key == .second) != polishOnMainKey
    }
}
