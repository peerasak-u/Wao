import Foundation
import WaoCore
import WaoInference

/// Drives `SessionMachine` and applies its effects. The only writer of `state.json` and `level`.
actor DictationSession {
    static let spokenNumbersKey = "poopeySpokenNumbers"
    static let spokenListsKey = "poopeySpokenLists"
    static let previewEvery: Duration = .milliseconds(700)
    /// Previews transcribe only the end of the utterance: the keyboard shows two or three lines, and a whole
    /// long utterance each time would keep the CPU busy and delay the final transcription.
    static let previewWindowSeconds = 6.0
    /// A session may stay open for hours. The model is dropped after this long unused so the app stays small in
    /// the background, where iOS kills the biggest apps first; the mic stays open and the next utterance reloads it.
    static let modelKeepAlive: Duration = .seconds(10 * 60)

    struct Snapshot: Sendable {
        var state: SessionState
        var lastResult: Transcription?
    }

    /// A model that is ready on disk.
    struct Source: Equatable, Sendable {
        let model: SpeechModel
        let directory: URL
    }

    private(set) var state: SessionState = .off
    private var lastResult: Transcription?
    private var transcriber: (any SpeechRecognizer)?
    private var loading: Task<any SpeechRecognizer, Error>?
    private var source: Source?
    private var lexicon: Lexicon
    private var idleTimer: Task<Void, Never>?
    private var modelTimer: Task<Void, Never>?
    private var idleTimeout: TimeInterval?
    private var preview: Task<Void, Never>?
    private var lastCommandID: UUID?
    private var commandObserver: DarwinObserver?

    private let bridge: Bridge?
    private let capture = AudioCapture()
    private let onChange: @Sendable (Snapshot) -> Void

    init(bridge: Bridge?, lexicon: Lexicon, length: SessionLength, onChange: @escaping @Sendable (Snapshot) -> Void) {
        self.bridge = bridge
        self.lexicon = lexicon
        self.idleTimeout = length.idleTimeout
        self.onChange = onChange
        try? bridge?.write(SessionState.off)
        bridge?.writeLevel(0)
    }

    func listenForKeyboard() {
        guard commandObserver == nil else { return }
        commandObserver = DarwinObserver(.command) { [weak self] in
            Task { await self?.receiveCommandFile() }
        }
        capture.onLevel = { [bridge] level in bridge?.writeLevel(level) }
        capture.onLimit = { [weak self] in
            Task { await self?.send(.command(Command(kind: .stop), now: Date())) }
        }
    }

    func isLoaded(_ source: Source) -> Bool { transcriber != nil && self.source == source }

    /// Loads another model than the one in use in its place; an utterance being transcribed finishes with the old one.
    func load(_ source: Source) async throws {
        if source != self.source { forgetModel() }
        self.source = source
        _ = try await model()
    }

    /// For a model that was switched away from or deleted. Nothing can be dictated until another is loaded.
    func forgetModel() {
        source = nil
        transcriber = nil
        loading = nil
    }

    /// The model costs hundreds of MB while iOS keeps the app alive in the background, so it is dropped when the
    /// session closes or memory runs low, and the next utterance or session loads it again.
    func releaseModel() {
        switch state {
        case .listening, .transcribing: break
        case .off, .idle, .done, .failed:
            transcriber = nil
            loading = nil
        }
    }

    private func model() async throws -> any SpeechRecognizer {
        if let transcriber { return transcriber }
        guard let source else { throw SessionError.modelNotLoaded }
        let lexicon = lexicon
        let task = loading ?? Task.detached(priority: .userInitiated) {
            try source.model.load(from: source.directory, lexicon: lexicon)
        }
        loading = task
        do {
            let loaded = try await task.value
            if loading == task {
                loading = nil
                transcriber = loaded
                // The words may have changed while it loaded.
                loaded.use(self.lexicon)
            }
            return loaded
        } catch {
            if loading == task { loading = nil }
            throw error
        }
    }

    /// Reaches the loaded model without reloading it; a transcription already running finishes with the old list.
    func use(_ lexicon: Lexicon) {
        self.lexicon = lexicon
        transcriber?.use(lexicon)
    }

    /// An open session waiting for the keyboard takes the new length at once. After an utterance the state keeps
    /// its result for the keyboard, so only the timer changes.
    func use(_ length: SessionLength) {
        idleTimeout = length.idleTimeout
        switch state {
        case .idle: send(.begin(now: Date()))
        case .done, .failed: apply(idleTimeout.map { .armIdleTimer(fireAt: Date() + $0) } ?? .cancelIdleTimer)
        case .off, .listening, .transcribing: break
        }
    }

    /// Opens the mic. iOS refuses to start recording in the background, except to resume after an interruption.
    /// The model may have been dropped while unused; the next utterance loads it again.
    func begin() throws {
        guard source != nil else { throw SessionError.modelNotLoaded }
        if !capture.isRunning { try capture.start() }
        // A command left over from before this session must not start a recording.
        lastCommandID = (try? bridge?.readCommand())?.id
        send(.begin(now: Date()))
    }

    func end() {
        send(.end)
    }

    /// The in-app mic test drives the same state machine without going through the keyboard's file.
    func sendLocal(_ command: Command) {
        send(.command(command, now: Date()))
    }

    private func receiveCommandFile() {
        guard let command = try? bridge?.readCommand(), command.id != lastCommandID else { return }
        lastCommandID = command.id
        send(.command(command, now: Date()))
    }

    private func send(_ event: SessionEvent) {
        let (next, effects) = SessionMachine.reduce(state, event, idleTimeout: idleTimeout)
        if next != state {
            state = next
            keepModel(for: next)
            if case .listening = next {} else {
                preview?.cancel()
                preview = nil
            }
            if next == .off { releaseModel() }
            try? bridge?.write(next)
            BridgeSignal.state.post()
            onChange(Snapshot(state: next, lastResult: lastResult))
        }
        effects.forEach(apply)
    }

    private func apply(_ effect: SessionEffect) {
        switch effect {
        case .closeMic:
            idleTimer?.cancel()
            capture.stop()
            bridge?.writeLevel(0)
        case .beginCapture(let id, let language):
            idleTimer?.cancel()
            capture.beginUtterance()
            preview?.cancel()
            preview = previewLoop(id: id, language: language)
        case .discardCapture:
            _ = capture.endUtterance()
            bridge?.writeLevel(0)
        case .transcribe(let id, let language):
            let audio = capture.endUtterance()
            bridge?.writeLevel(0)
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else { return }
                let event: SessionEvent
                do {
                    let recognizer = try await model()
                    var result = try recognizer.transcribe(audio, language: language, decoding: .beam)
                    if recognizer is PoopeyTranscriber {
                        if UserDefaults.standard.bool(forKey: Self.spokenListsKey) { result.formatSpokenLists() }
                        if UserDefaults.standard.bool(forKey: Self.spokenNumbersKey) { result.formatSpokenNumbers() }
                    }
                    await record(result)
                    event = .transcribed(id: id, text: result.text, now: Date())
                } catch {
                    event = .transcriptionFailed(id: id, reason: String(describing: error), now: Date())
                }
                await send(event)
            }
        case .cancelIdleTimer:
            idleTimer?.cancel()
            idleTimer = nil
        case .armIdleTimer(let fireAt):
            idleTimer?.cancel()
            idleTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, fireAt.timeIntervalSinceNow)))
                guard !Task.isCancelled else { return }
                await self?.send(.idleTimerFired)
            }
        }
    }

    /// Arms the model's release whenever the session starts waiting, and keeps it while an utterance needs it.
    private func keepModel(for state: SessionState) {
        modelTimer?.cancel()
        modelTimer = nil
        switch state {
        case .idle, .done, .failed:
            modelTimer = Task { [weak self] in
                try? await Task.sleep(for: Self.modelKeepAlive)
                guard !Task.isCancelled else { return }
                await self?.releaseModel()
            }
        case .off, .listening, .transcribing:
            break
        }
    }

    /// Re-transcribes the end of the utterance while it is being recorded. One preview runs at a time, started
    /// at most every `previewEvery`, at a lower priority than the final transcription. On a phone too slow to
    /// preview within `previewEvery`, the loop rests as long as the last preview took instead of pinning a core.
    private func previewLoop(id: UUID, language: Language) -> Task<Void, Never> {
        Task.detached(priority: .utility) { [capture, weak self] in
            guard let transcriber = try? await self?.model() else { return }
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let started = clock.now
                let (audio, clipped) = capture.recent(seconds: Self.previewWindowSeconds)
                if audio.count >= AudioFile.sampleRate,
                   let result = try? transcriber.transcribe(audio, language: language, decoding: .greedy),
                   // A window of trailing silence reads as nothing; keep the words already shown.
                   !result.text.isEmpty, !Task.isCancelled {
                    await self?.send(.heard(id: id, Heard(text: result.text, clipped: clipped)))
                }
                let took = clock.now - started
                try? await clock.sleep(for: max(Self.previewEvery - took, took))
            }
        }
    }

    private func record(_ result: Transcription) {
        lastResult = result
    }
}

enum SessionError: LocalizedError {
    case modelNotLoaded

    var errorDescription: String? {
        switch self {
        case .modelNotLoaded: "ยังไม่ได้โหลดโมเดล (Model not loaded)"
        }
    }
}
