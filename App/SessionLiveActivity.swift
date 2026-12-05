import ActivityKit

/// Keeps one Live Activity in step with the keyboard session: shown while it is open, ended when it closes.
@MainActor
final class SessionLiveActivity {
    private typealias Phase = WaoSessionAttributes.ContentState.Phase

    private var shown: Phase?

    /// A Live Activity left from an app that was killed is taken over, not doubled.
    func show(_ phase: WaoSessionAttributes.ContentState.Phase) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, phase != shown else { return }
        let content = ActivityContent(state: WaoSessionAttributes.ContentState(phase: phase), staleDate: nil)
        if let activity = Activity<WaoSessionAttributes>.activities.first {
            Task { await activity.update(content) }
            shown = phase
        } else if (try? Activity.request(attributes: WaoSessionAttributes(), content: content)) != nil {
            shown = phase
        }
    }

    func end() {
        shown = nil
        for activity in Activity<WaoSessionAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
