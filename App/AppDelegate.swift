import UIKit
import WaoCore
import WaoInference

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Made at launch rather than with the UI: iOS may relaunch the app in the background only to hand it a
    /// finished transfer, and the session must exist under the same identifier to receive it.
    static let downloaders = Dictionary(uniqueKeysWithValues: SpeechModel.allCases.map { model in
        (model, ModelDownloader(
            store: ModelStore(directory: model.directory, manifest: model.manifest),
            configuration: .background(withIdentifier: sessionIdentifier(model))))
    })

    /// The first model's has no suffix: it is the one downloads under way were started with.
    private static func sessionIdentifier(_ model: SpeechModel) -> String {
        let base = "com.peerasak.wao.model-download"
        return model == .openThai ? base : "\(base).\(model.rawValue)"
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = Self.downloaders
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        nonisolated(unsafe) let completion = completionHandler
        guard let model = SpeechModel.allCases.first(where: { Self.sessionIdentifier($0) == identifier }) else { return completion() }
        Self.downloaders[model]!.handleBackgroundEvents { completion() }
    }
}
