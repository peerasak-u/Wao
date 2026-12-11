import ActivityKit

/// The keyboard session as the Dynamic Island and the Lock Screen show it. The app is its only writer.
struct WaoSessionAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable {
            case ready, listening, transcribing
        }

        var phase: Phase
    }
}
