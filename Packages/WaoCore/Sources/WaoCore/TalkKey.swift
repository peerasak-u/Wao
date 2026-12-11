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

public enum TalkInput: Equatable, Sendable {
    case keyDown(at: Date)
    case keyUp(at: Date)
    /// The microphone opened. One can take seconds, during which the release waits; a hold is timed from here.
    case recordingStarted(at: Date)
    /// A tap from outside the keyboard (the menu, `waomac://toggle`): starts or stops whatever the activation.
    case toggle
    case cancel
    case transcriptionFinished
}

public enum TalkEffect: Equatable, Sendable {
    case startRecording
    case stopAndTranscribe
    case discardRecording
}

/// The talk key's transitions. The app feeds it key events and applies the effects; it holds no other state.
public struct TalkKeyMachine: Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        /// Recording, with the key still down since that time.
        case held(since: Date)
        /// Recording, with the key up; the next press stops.
        case latched
        case transcribing
    }

    public var activation: TalkActivation
    /// In `holdOrToggle`, a press released sooner than this is a tap.
    public let holdThreshold: TimeInterval
    public private(set) var phase: Phase = .idle

    public init(activation: TalkActivation = .standard, holdThreshold: TimeInterval = 0.3) {
        self.activation = activation
        self.holdThreshold = holdThreshold
    }

    public var isRecording: Bool {
        switch phase {
        case .held, .latched: true
        case .idle, .transcribing: false
        }
    }

    public mutating func handle(_ input: TalkInput) -> [TalkEffect] {
        switch (phase, input) {
        case (.idle, .keyDown(let at)):
            phase = activation == .toggle ? .latched : .held(since: at)
            return [.startRecording]
        case (.idle, .toggle):
            phase = .latched
            return [.startRecording]

        // A key held down repeats its key-down.
        case (.held, .keyDown):
            return []
        case (.held, .recordingStarted(let at)):
            phase = .held(since: at)
            return []
        case (.held(let since), .keyUp(let at)):
            if activation == .holdOrToggle, at.timeIntervalSince(since) < holdThreshold {
                phase = .latched
                return []
            }
            phase = .transcribing
            return [.stopAndTranscribe]

        case (.latched, .keyDown), (.held, .toggle), (.latched, .toggle):
            phase = .transcribing
            return [.stopAndTranscribe]

        case (.held, .cancel), (.latched, .cancel):
            phase = .idle
            return [.discardRecording]

        case (.transcribing, .transcriptionFinished):
            phase = .idle
            return []

        // A release after the press that latched or stopped, and anything while a transcription runs.
        default:
            return []
        }
    }
}
