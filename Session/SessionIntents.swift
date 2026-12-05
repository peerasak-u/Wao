import AppIntents

/// Opens the keyboard session without bringing the app forward: from the Dynamic Island, Control Center or the
/// Action Button. iOS lets an audio-recording intent start the mic in the background as long as a Live Activity
/// shows it, which is why the app starts the Live Activity before the mic. `LiveActivityIntent` is what makes it run
/// in the app's process; on its own it would run in the widget extension, which has no session to open.
@available(iOS 18.0, *)
struct StartSessionIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "เปิดไมค์เว่า"
    static let description = IntentDescription("เปิดเซสชันให้คีย์บอร์ดเว่าฟังได้ โดยไม่ต้องสลับไปที่แอป")

    func perform() async throws -> some IntentResult {
        #if WAO_APP
        await AppModel.shared.beginSessionFromIntent()
        #endif
        return .result()
    }
}

struct EndSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "ปิดไมค์เว่า"

    func perform() async throws -> some IntentResult {
        #if WAO_APP
        await AppModel.shared.endSession()
        #endif
        return .result()
    }
}
