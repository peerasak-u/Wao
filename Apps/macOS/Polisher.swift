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
            if settings.models != oldValue.models || settings.codexEfforts != oldValue.codexEfforts
                || settings.provider != oldValue.provider || settings.programs != oldValue.programs
                || settings.presets != oldValue.presets || settings.prompts != oldValue.prompts { trial = nil }
        }
    }

    /// What the last check found, per service; missing until the first check answers.
    private(set) var statuses: [PolishProvider: ServiceStatus] = [:]
    private(set) var codexModels: [CodexModel] = []
    private(set) var checkedAt: Date?
    private(set) var isChecking = false
    private(set) var trial: Trial?
    @ObservationIgnored private var round = 0

    /// A service is chosen and, if it takes a key, the key is in. A missing or logged-out CLI is found at call time
    /// and says so in its notice.
    var isReady: Bool {
        guard let provider = settings.provider else { return false }
        if case .api = provider.spec.transport { return !key(for: provider).isEmpty }
        return true
    }

    /// Dictation keeps its machine's keys in step; the setting has one owner, here.
    @ObservationIgnored var onAlwaysPolishChange: (Bool) -> Void = { _ in }
    private var keys: [PolishProvider: String] = [:]
    @ObservationIgnored private let words: () -> [String]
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

    private var cli: CLIRunner { CLIRunner(programs: settings.programs) }

    /// An API service's key, kept in the Keychain; "" when there is none.
    func key(for provider: PolishProvider) -> String { keys[provider] ?? "" }

    func setKey(_ key: String, for provider: PolishProvider) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key != self.key(for: provider) else { return }
        keys[provider] = key
        PolishKeychain.setKey(key, for: provider)
        trial = nil
        Task { await check(provider, round: round) }
    }

    func setProgram(_ path: String, for tool: CLITool) {
        let before = settings.programs
        settings.setProgram(path, for: tool)
        guard settings.programs != before else { return }
        Task { await checkAll() }
    }

    /// Never throws; takes at most the service's time limit; cancelling it stops the request or the CLI.
    func polish(_ raw: String) async -> PolishOutcome {
        guard isReady, let provider = settings.provider else { return .fellBack(.notConfigured) }
        let engine = PolishEngine(provider: provider, model: settings.model(for: provider), apiKey: keys[provider],
                                  chat: URLSessionChatTransport(), cli: cli,
                                  codexEffort: settings.codexEffort(in: codexModels))
        return await engine.polish(PolishPrompt(text: raw, words: words(),
                                                 instructions: settings.preset(for: provider).text))
    }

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

    /// Every service at once; the slowest CLI sets how long it takes.
    func checkAll() async {
        round += 1
        let round = round
        isChecking = true
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadCodexModels(round: round) }
            for provider in PolishProvider.allCases {
                group.addTask { await self.check(provider, round: round) }
            }
        }
        guard round == self.round else { return }
        checkedAt = .now
        isChecking = false
    }

    private func loadCodexModels(round: Int) async {
        let call = CLIInvocation(arguments: [.text("debug"), .text("models")], stdin: nil)
        let result = try? await cli.run(call, tool: .codex)
        guard round == self.round else { return }
        codexModels = result?.exitCode == 0 ? CodexModel.catalog(result?.stdout ?? "") : []
    }

    /// A check that a newer round overtook, say one begun before the user typed a path, is dropped.
    private func check(_ provider: PolishProvider, round: Int) async {
        let status = await ServiceStatus.probe(provider, settings: settings, hasKey: !key(for: provider).isEmpty, with: cli)
        if round == self.round { statuses[provider] = status }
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
