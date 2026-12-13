import AVFoundation
import Combine
import SwiftUI
import WaoCore
import WaoInference

@MainActor
final class AppModel: ObservableObject {
    /// One model for the whole process: an intent may launch the app in the background, with no scene to own it.
    static let shared = AppModel()

    @Published var onboarding: OnboardingStep {
        didSet { UserDefaults.standard.set(onboarding.rawValue, forKey: "onboardingStep") }
    }

    func refreshPermission() {
        micPermission = AVAudioApplication.shared.recordPermission
    }

    @Published private(set) var speechModel: SpeechModel
    @Published private(set) var models: [SpeechModel: ModelState]
    /// What the chosen model's files are up to.
    var model: ModelState { models[speechModel] ?? .missing }
    enum MicTest: Equatable {
        case ready
        case recording(since: Date, heard: Heard?)
        case transcribing(heard: Heard?)
        case done(Transcription)
    }

    @Published private(set) var session: SessionState = .off
    @Published private(set) var test = MicTest.ready
    /// The mic test opened the session itself and will close it again; the user has not started one.
    @Published private(set) var testOwnsSession = false
    @Published private(set) var isLoading = false
    @Published var error: String?
    @Published var micPermission = AVAudioApplication.shared.recordPermission
    @Published var vocabulary = VocabularyStore.load()
    @Published var sessionLength: SessionLength {
        didSet {
            UserDefaults.standard.set(sessionLength.rawValue, forKey: Self.sessionLengthKey)
            let length = sessionLength
            Task { await dictation.use(length) }
        }
    }
    /// Times today the keyboard had to send the user here to open a session.
    @Published private(set) var tripsToday = 0
    /// The keyboard's mic key sent the user here; the home screen points them back. Cleared when they leave.
    @Published var arrivedFromKeyboard = false

    private static let sessionLengthKey = "sessionLength"
    /// Set when the user closes the session here, so coming back to the app does not open it again behind their back.
    private static let userClosedKey = "sessionClosedByUser"
    private let bridge: Bridge?
    /// The session was open when an interruption (a call, Siri) took the mic; it reopens when the interruption ends.
    private var resumeAfterInterruption = false
    private let liveActivity = SessionLiveActivity()

    private let choice = SpeechModelChoice()
    private var dictation: DictationSession!
    private var interruptionObserver: NSObjectProtocol?
    private var memoryWarningObserver: NSObjectProtocol?
    private var vocabularyCommit: AnyCancellable?
    private var testID: UUID?
    private var testStartedAt = Date()

    private init() {
        let selected = choice.model { AppDelegate.downloaders[$0]!.store.hasDirectory }
        speechModel = selected
        let states = AppDelegate.downloaders.mapValues { $0.store.state() }
        models = states
        let saved = UserDefaults.standard.string(forKey: "onboardingStep")
        let existing = states.values.contains(where: { $0.isReady }) || KeyboardConnection.hasConnected
        let initial = OnboardingStep.resume(saved: saved, existing: existing, modelReady: states[selected]?.isReady == true)
        onboarding = initial
        if saved != initial.rawValue { UserDefaults.standard.set(initial.rawValue, forKey: "onboardingStep") }
        let length = UserDefaults.standard.string(forKey: Self.sessionLengthKey).flatMap(SessionLength.init) ?? .never
        sessionLength = length
        let bridge = try? Bridge.shared()
        self.bridge = bridge
        for (model, downloader) in AppDelegate.downloaders {
            downloader.observe { state in
                DispatchQueue.main.async { [weak self] in self?.models[model] = state }
            }
        }
        dictation = DictationSession(bridge: bridge, lexicon: vocabulary.lexicon, length: length) { [weak self] snapshot in
            Task { @MainActor in self?.observe(snapshot) }
        }
        Task { await dictation.listenForKeyboard() }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            MainActor.assumeIsolated { self?.interrupted(type) }
        }
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { await self?.dictation.releaseModel() }
        }
        if bridge == nil { error = "App Group container unavailable; the keyboard cannot reach the app." }
        vocabularyCommit = $vocabulary.dropFirst().removeDuplicates()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] book in self?.commit(book) }
    }

    /// iOS may kill a backgrounded app before the debounced save fires.
    func commitVocabularyNow() {
        commit(vocabulary)
    }

    private func commit(_ book: VocabularyBook) {
        do {
            try VocabularyStore.save(book)
        } catch {
            self.error = "บันทึกคลังคำศัพท์ไม่สำเร็จ: \(error.localizedDescription)"
        }
        let lexicon = book.lexicon
        Task { await dictation.use(lexicon) }
    }

    var isSessionLive: Bool { session != .off }
    var isKeyboardSessionOn: Bool { isSessionLive && !testOwnsSession }

    /// The choice waits for an utterance or a load under way to end.
    var canSwitchModel: Bool { !isLoading && !session.isBusy }

    /// Takes effect at once when the model is on disk; otherwise the setup step asks to download it. A download of
    /// the model switched away from goes on.
    func choose(_ new: SpeechModel) async {
        guard new != speechModel, canSwitchModel else { return }
        choice.chosen = new
        speechModel = new
        if isSessionLive, model.isReady { return await loadModel() }
        // An open session would wait for words nothing could transcribe.
        if isSessionLive { await dictation.end() }
        await dictation.forgetModel()
    }

    /// Cancels a model's download, or deletes it from the phone. The model in use waits for the session to be idle.
    func remove(_ target: SpeechModel) async {
        if target == speechModel {
            guard canSwitchModel else { return }
            if isSessionLive { await dictation.end() }
            await dictation.forgetModel()
        }
        AppDelegate.downloaders[target]!.remove()
    }

    /// Starts, resumes, or retries; whatever is on disk is kept. Several models may download at once.
    func download(_ target: SpeechModel? = nil) {
        AppDelegate.downloaders[target ?? speechModel]!.start()
    }

    func pauseDownload(_ target: SpeechModel? = nil) {
        AppDelegate.downloaders[target ?? speechModel]!.pause()
    }

    func requestMicrophone() async {
        _ = await AVAudioApplication.requestRecordPermission()
        micPermission = AVAudioApplication.shared.recordPermission
    }

    func loadModel() async {
        guard case .ready(let directory) = model, !isLoading else { return }
        let source = DictationSession.Source(model: speechModel, directory: directory)
        guard await !dictation.isLoaded(source) else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            try await dictation.load(source)
        } catch {
            self.error = "Model load failed: \(error)"
        }
    }

    /// From the keyboard's mic key, by the wao://session link.
    func beginSessionFromKeyboard() async {
        arrivedFromKeyboard = true
        await beginSession()
    }

    func beginSession() async {
        testOwnsSession = false
        UserDefaults.standard.set(false, forKey: Self.userClosedKey)
        await openSession()
    }

    /// From the Dynamic Island, Control Center or the Action Button. The Live Activity must exist before the mic
    /// opens: it is what lets iOS start recording while the app is in the background.
    func beginSessionFromIntent() async {
        // A tap on a Live Activity whose session is fine must not restart anything under the keyboard.
        guard !isKeyboardSessionOn else { return }
        liveActivity.show(.ready)
        await beginSession()
        if !isSessionLive { liveActivity.end() }
    }

    /// Any visit to the app reopens a session that died in the background, unless the user closed it here.
    func beginSessionIfWanted() async {
        refreshTrips()
        guard !isSessionLive, model.isReady, micPermission == .granted,
              !UserDefaults.standard.bool(forKey: Self.userClosedKey) else { return }
        await beginSession()
    }

    func refreshTrips() {
        let today = Calendar.current.startOfDay(for: Date())
        tripsToday = bridge?.readTrips().filter { $0.at >= today }.count ?? 0
    }

    /// Ends the session for the interruption and tries to reopen it afterwards. iOS may refuse to restart the mic in
    /// the background; the session then stays closed and the keyboard's next tap opens the app as before.
    private func interrupted(_ type: AVAudioSession.InterruptionType) {
        switch type {
        case .began:
            guard isSessionLive else { return }
            resumeAfterInterruption = isKeyboardSessionOn
            Task { await dictation.end() }
        case .ended:
            guard resumeAfterInterruption else { return }
            resumeAfterInterruption = false
            Task { try? await dictation.begin() }
        @unknown default:
            break
        }
    }

    @discardableResult
    private func openSession() async -> Bool {
        if micPermission == .undetermined { await requestMicrophone() }
        guard micPermission == .granted else {
            error = "ต้องอนุญาตไมโครโฟนก่อน"
            return false
        }
        await loadModel()
        do {
            try await dictation.begin()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func endSession() async {
        UserDefaults.standard.set(true, forKey: Self.userClosedKey)
        resumeAfterInterruption = false
        await dictation.end()
    }

    func toggleTest() async {
        switch test {
        case .recording: await dictation.sendLocal(Command(kind: .stop))
        case .transcribing: break
        case .ready, .done: await startTest()
        }
    }

    private func startTest() async {
        if isSessionLive {
            await loadModel()
        } else {
            testOwnsSession = true
            guard await openSession() else {
                testOwnsSession = false
                return
            }
        }
        let start = Command(kind: .start(.thaiEnglishMix))
        testID = start.id
        testStartedAt = Date()
        await dictation.sendLocal(start)
    }

    private func observe(_ snapshot: DictationSession.Snapshot) {
        session = snapshot.state
        if snapshot.state == .off { testOwnsSession = false }
        syncLiveActivity()
        guard let id = testID else { return }
        switch snapshot.state {
        case .listening(let current, _, let heard) where current == id:
            test = .recording(since: testStartedAt, heard: heard)
        case .transcribing(let current) where current == id:
            if case .recording(_, let heard) = test { test = .transcribing(heard: heard) } else { test = .transcribing(heard: nil) }
        case .done(let current, _) where current == id:
            finishTest()
            test = snapshot.lastResult.map(MicTest.done) ?? .ready
        case .failed(let current, let reason) where current == id:
            finishTest()
            test = .ready
            error = "ถอดเสียงไม่สำเร็จ: \(reason)"
        case .off:
            // The session closed under the test: ended by the user, an interruption, or the idle timer.
            testID = nil
            test = .ready
        default:
            break
        }
    }

    private func syncLiveActivity() {
        guard isKeyboardSessionOn else { return liveActivity.end() }
        switch session {
        case .listening: liveActivity.show(.listening)
        case .transcribing: liveActivity.show(.transcribing)
        case .off, .idle, .done, .failed: liveActivity.show(.ready)
        }
    }

    /// Leaves the session as the test found it: closed if the test opened it, otherwise back to waiting.
    private func finishTest() {
        testID = nil
        let close = testOwnsSession
        Task {
            if close {
                await dictation.end()
            } else {
                try? await dictation.begin()
            }
        }
    }
}

extension AppModel.MicTest {
    enum Step { case ready, recording, transcribing, done }

    var step: Step {
        switch self {
        case .ready: .ready
        case .recording: .recording
        case .transcribing: .transcribing
        case .done: .done
        }
    }

    var isRecording: Bool { step == .recording }
    var isTranscribing: Bool { step == .transcribing }
}
