import Foundation

enum OnboardingStep: String {
    case keyboard, verify, download, trial, success, replace, finished

    var number: Int {
        switch self {
        case .keyboard, .verify: 1
        case .download: 2
        case .trial, .success, .replace, .finished: 3
        }
    }

    static func resume(saved: String?, existing: Bool, modelReady: Bool) -> Self {
        guard let saved, let step = Self(rawValue: saved) else {
            return existing ? .finished : .keyboard
        }
        switch step {
        case .download, .trial: return modelReady ? .trial : .download
        default: return step
        }
    }
}

/// Keyboard insertion and the app's session update can arrive in either order.
struct TrialResult {
    var previous: UUID?
    var spoken = ""

    mutating func accept(id: UUID, transcript: String, field: String) -> Bool {
        guard id != previous, !transcript.isEmpty, field.contains(transcript) else { return false }
        previous = id
        spoken = transcript
        return true
    }
}
