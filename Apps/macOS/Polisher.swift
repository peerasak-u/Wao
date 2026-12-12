import Foundation
import KeyboardShortcuts
import Observation
import Security
import WaoCore

extension KeyboardShortcuts.Name {
    static let polish = Self("polish", initial: .init(.space, modifiers: [.option, .shift]))
}

/// The user's เรียบเรียง setup, and the one way the app polishes a text.
@MainActor @Observable
final class Polisher {
    struct Trial: Equatable {
        var outcome: PolishOutcome?
        var seconds: Double = 0
    }

    var settings: PolishSettings {
        didSet {
            guard settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Self.settingsKey) }
            onAlwaysPolishChange(settings.alwaysPolish)
            if settings.provider != oldValue.provider { trial = nil }
        }
    }

    /// The chosen API service's key, kept in the Keychain; "" when there is none.
    var apiKey: String {
        get { settings.provider.map { keys[$0] ?? "" } ?? "" }
        set {
            guard let provider = settings.provider else { return }
            let key = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            keys[provider] = key
            PolishKeychain.setKey(key, for: provider)
            trial = nil
            Task { await refreshReadiness() }
        }
    }

    /// The chosen service's model, for the pane's text field.
    var model: String {
        get { settings.provider.map { settings.model(for: $0) } ?? "" }
        set { if let provider = settings.provider { settings.setModel(newValue, for: provider) } }
    }

    private(set) var readiness = PolishReadiness.needsProvider
    private(set) var trial: Trial?

    /// A service is chosen and, if it takes a key, the key is in. A missing or logged-out CLI is found at call time
    /// and says so in its notice.
    var isReady: Bool {
        guard let provider = settings.provider else { return false }
        if case .api = provider.spec.transport { return !apiKey.isEmpty }
        return true
    }

    /// Dictation keeps its machine's keys in step; the setting has one owner, here.
    @ObservationIgnored var onAlwaysPolishChange: (Bool) -> Void = { _ in }
    private var keys: [PolishProvider: String] = [:]
    @ObservationIgnored private let words: () -> [String]
    @ObservationIgnored private let cli = CLIRunner()
    private static let settingsKey = "polishSettings"
    static let sample = "ข้อหนึ่งกินข้าวข้อสองกินยาข้อสามกินน้ำ"

    init(words: @escaping () -> [String]) {
        self.words = words
        settings = UserDefaults.standard.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(PolishSettings.self, from: $0) } ?? PolishSettings()
        for provider in PolishProvider.allCases {
            if case .api = provider.spec.transport { keys[provider] = PolishKeychain.key(for: provider) }
        }
    }

    /// Never throws; takes at most the service's time limit; cancelling it stops the request or the CLI.
    func polish(_ raw: String) async -> PolishOutcome {
        guard isReady, let provider = settings.provider else { return .fellBack(.notConfigured) }
        let engine = PolishEngine(provider: provider, model: settings.model(for: provider), apiKey: keys[provider],
                                  chat: URLSessionChatTransport(), cli: cli)
        return await engine.polish(PolishPrompt(text: raw, words: words()))
    }

    /// ลองดู: polishes the sample list and times it.
    func tryIt() {
        trial = Trial()
        Task {
            let clock = ContinuousClock()
            let started = clock.now
            let outcome = await polish(Self.sample)
            let took = (clock.now - started).components
            trial = Trial(outcome: outcome, seconds: Double(took.seconds) + Double(took.attoseconds) / 1e18)
        }
    }

    func refreshReadiness() async {
        guard let provider = settings.provider else { return readiness = .needsProvider }
        switch provider.spec.transport {
        case .api: readiness = apiKey.isEmpty ? .needsKey : .ready(binary: nil)
        case .cli(let tool): readiness = await PolishReadiness.probe(tool, with: cli)
        }
    }
}

/// API keys as generic passwords, one per service.
enum PolishKeychain {
    private static let service = "com.peerasak.wao.mac.polish"

    static func key(for provider: PolishProvider) -> String? {
        var result: AnyObject?
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue, kSecReturnData as String: true,
        ]
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// An empty key removes the item.
    static func setKey(_ key: String, for provider: PolishProvider) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
        SecItemDelete(query as CFDictionary)
        guard !key.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }
}
