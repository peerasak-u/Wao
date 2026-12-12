import AppKit
import KeyboardShortcuts
import Observation
import WaoCore
import WaoInference

extension KeyboardShortcuts.Name {
    static let talk = Self("talk", initial: .init(.space, modifiers: [.option]))
}

/// Turns the talk key into text in the front app: feeds `TalkKeyMachine` and carries out its effects.
@MainActor @Observable
final class Dictation {
    enum Status: Equatable {
        case idle
        case recording
        case transcribing
        /// The text went into the app; shown for a moment, then back to idle.
        case pasted
        /// Shown for a moment, then back to idle.
        case notice(Notice)
    }

    enum Notice: Equatable {
        case copied
        case nothingHeard
        case needsModel
        case needsMicrophone
        case failed(String)

        var text: String {
            switch self {
            case .copied: "คัดลอกแล้ว กด ⌘V"
            case .nothingHeard: "ไม่ได้ยินเสียงพูด"
            case .needsModel: "ยังไม่มีโมเดล เลือกได้ในตั้งค่า"
            case .needsMicrophone: "ต้องอนุญาตไมโครโฟนก่อน"
            case .failed(let reason): reason
            }
        }

        var symbol: String {
            switch self {
            case .copied: "doc.on.clipboard"
            case .nothingHeard: "ear"
            case .needsModel: "square.and.arrow.down"
            case .needsMicrophone: "mic.slash"
            case .failed: "exclamationmark.triangle"
            }
        }
    }

    private(set) var status = Status.idle
    /// The app the text goes into, as it was when the recording started.
    private(set) var frontApp: NSRunningApplication?
    /// The microphone's loudness while recording, 0...1.
    private(set) var level: Float = 0
    /// The words of the recording so far, from the previews.
    private(set) var heard: Heard?

    var activation: TalkActivation {
        didSet {
            UserDefaults.standard.set(activation.rawValue, forKey: Self.activationKey)
            machine.activation = activation
        }
    }

    var language: Language {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey) }
    }

    /// Shorter than this is a slip of the key, not speech.
    static let shortest = AudioFile.sampleRate / 4
    static let previewEvery: Duration = .milliseconds(700)
    /// Previews transcribe only the end of the recording: the overlay shows two lines, and the whole of a long
    /// recording each time would keep the CPU busy and delay the final transcription.
    static let previewWindowSeconds = 6.0
    private static let activationKey = "talkActivation"
    private static let languageKey = "language"
    private static let askedAccessibilityKey = "askedAccessibility"

    @ObservationIgnored private var machine: TalkKeyMachine
    @ObservationIgnored private var recorder = Recorder()
    @ObservationIgnored private let transcriber: Transcriber
    @ObservationIgnored private let library: ModelLibrary
    @ObservationIgnored private let microphones: Microphones
    @ObservationIgnored private var escape: Task<Void, Never>?
    @ObservationIgnored private var backToIdle: Task<Void, Never>?
    @ObservationIgnored private var preview: Task<Void, Never>?
    /// Asks the app to show settings, for a notice the user can only fix there.
    @ObservationIgnored var openSettings: (SettingsPane) -> Void = { _ in }

    init(transcriber: Transcriber, library: ModelLibrary, microphones: Microphones) {
        self.transcriber = transcriber
        self.library = library
        self.microphones = microphones
        let defaults = UserDefaults.standard
        let activation = defaults.string(forKey: Self.activationKey).flatMap(TalkActivation.init) ?? .standard
        self.activation = activation
        language = defaults.string(forKey: Self.languageKey).flatMap(Language.init) ?? .thaiEnglishMix
        machine = TalkKeyMachine(activation: activation)
        listen(to: recorder)
        KeyboardShortcuts.onKeyDown(for: .talk) { [weak self] in self?.handle(.keyDown(.main, at: Date())) }
        KeyboardShortcuts.onKeyUp(for: .talk) { [weak self] in self?.handle(.keyUp(.main, at: Date())) }
    }

    var isRecording: Bool { status == .recording }

    /// Only the recorder in use is heard: one set aside can still call back.
    private func listen(to recorder: Recorder) {
        recorder.onLevel = { [weak self, weak recorder] level in
            Task { @MainActor in
                guard let self, self.recorder === recorder else { return }
                self.level = level
            }
        }
        // The microphone went away mid-sentence: keep what it heard.
        recorder.onInterrupted = { [weak self, weak recorder] in
            guard let self, self.recorder === recorder, isRecording else { return }
            handle(.toggle)
        }
    }

    func handle(_ input: TalkInput) {
        for effect in machine.handle(input) {
            apply(effect)
        }
    }

    private func apply(_ effect: TalkEffect) {
        switch effect {
        case .startRecording: start()
        case .stopAndTranscribe: finish()
        case .discardRecording:
            stopPreviews()
            _ = recorder.stop()
            stopListeningForEscape()
            level = 0
            status = .idle
        case .startPolishing, .cancelPolishing:
            break
        case .deliver(let text, _):
            deliver(text)
        }
    }

    private func deliver(_ text: String) {
        Task {
            switch await Paster.deliver(text) {
            case .pasted: linger(.pasted, for: .seconds(1))
            case .copied: show(.copied)
            }
        }
    }

    private func start() {
        guard let source = library.ready else { return refuse(.needsModel, open: .models) }
        switch Recorder.permission {
        case .authorized: break
        case .notDetermined:
            Task { _ = await Recorder.requestPermission() }
            return refuse(.needsMicrophone, open: nil)
        default: return refuse(.needsMicrophone, open: .general)
        }
        askForAccessibilityOnce()
        // One that CoreAudio left hanging is set aside for good.
        if recorder.isWedged {
            recorder = Recorder()
            listen(to: recorder)
        }
        do {
            try recorder.start(device: microphones.deviceToRecord)
        } catch {
            return refuse(.failed("เปิดไมโครโฟนไม่สำเร็จ: \(error.localizedDescription)"), open: nil)
        }
        // The release of a tap may have waited all that while.
        _ = machine.handle(.recordingStarted(at: Date()))
        backToIdle?.cancel()
        frontApp = Paster.lastFront
        heard = nil
        status = .recording
        listenForEscape()
        Task { await transcriber.prepare(source) }
        preview = previewLoop(source: source, language: language)
    }

    /// The machine has already started; it is told the recording never began.
    private func refuse(_ notice: Notice, open pane: SettingsPane?) {
        _ = machine.handle(.cancel)
        show(notice)
        if let pane { openSettings(pane) }
    }

    private func finish() {
        let previewing = stopPreviews()
        let audio = recorder.stop()
        stopListeningForEscape()
        level = 0
        guard audio.count >= Self.shortest, let source = library.ready else {
            _ = machine.handle(.transcriptionFinished(text: ""))
            status = .idle
            return
        }
        status = .transcribing
        let language = language
        Task {
            await previewing?.value
            var text = ""
            do {
                text = try await transcriber.transcribe(audio, with: source, language: language).text
                if text.isEmpty { show(.nothingHeard) }
            } catch {
                show(.failed("ถอดเสียงไม่สำเร็จ: \(error.localizedDescription)"))
            }
            handle(.transcriptionFinished(text: text))
        }
    }

    /// Re-transcribes the end of the recording while it goes on. One preview runs at a time, started at most every
    /// `previewEvery`; on a Mac too slow for that, the loop rests as long as the last preview took.
    private func previewLoop(source: Transcriber.Source, language: Language) -> Task<Void, Never> {
        Task { [recorder, transcriber] in
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let started = clock.now
                let (audio, clipped) = recorder.recent(seconds: Self.previewWindowSeconds)
                if audio.count >= AudioFile.sampleRate,
                   let text = try? await transcriber.preview(audio, with: source, language: language).text,
                   // A window of trailing silence reads as nothing; keep the words already shown.
                   !text.isEmpty, !Task.isCancelled {
                    // A preview of only the last seconds adds to the words shown, so those it no longer hears stay.
                    // The overlay shows the last two lines of them.
                    if clipped, let shown = heard {
                        heard = Heard(text: Words.stitch(shown.text, text), clipped: shown.clipped)
                    } else {
                        heard = Heard(text: text, clipped: clipped)
                    }
                }
                let took = clock.now - started
                try? await clock.sleep(for: max(Self.previewEvery - took, took))
            }
        }
    }

    /// Hands back the loop, so the final transcription can wait for a preview still running.
    @discardableResult private func stopPreviews() -> Task<Void, Never>? {
        let loop = preview
        loop?.cancel()
        preview = nil
        heard = nil
        return loop
    }

    private func show(_ notice: Notice) {
        linger(.notice(notice), for: .seconds(notice == .copied ? 3 : 2.5))
    }

    private func linger(_ shown: Status, for duration: Duration) {
        status = shown
        backToIdle?.cancel()
        backToIdle = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, status == shown else { return }
            status = .idle
        }
    }

    /// Esc belongs to the front app except while recording.
    private func listenForEscape() {
        escape?.cancel()
        escape = Task { [weak self] in
            for await event in KeyboardShortcuts.events(for: .init(.escape)) where event == .keyDown {
                self?.handle(.cancel)
            }
        }
    }

    private func stopListeningForEscape() {
        escape?.cancel()
        escape = nil
    }

    /// Pasting needs Accessibility; the system asks once, at the first dictation, and settings can ask again.
    private func askForAccessibilityOnce() {
        let defaults = UserDefaults.standard
        guard !Paster.isTrusted, !defaults.bool(forKey: Self.askedAccessibilityKey) else { return }
        defaults.set(true, forKey: Self.askedAccessibilityKey)
        Paster.askForAccessibility()
    }
}

extension Language {
    var title: String {
        switch self {
        case .thai: "ไทย"
        case .thaiEnglishMix: "ไทยปนอังกฤษ"
        }
    }
}

extension TalkActivation {
    var title: String {
        switch self {
        case .holdOrToggle: "กดค้างหรือแตะ"
        case .pushToTalk: "กดค้างไว้ขณะพูด"
        case .toggle: "แตะเพื่อเริ่มและหยุด"
        }
    }

    var detail: String {
        switch self {
        case .holdOrToggle: "กดค้างไว้แล้วปล่อยเมื่อพูดจบ หรือแตะครั้งเดียวแล้วแตะอีกครั้งเมื่อพูดจบ"
        case .pushToTalk: "ฟังเฉพาะตอนกดปุ่มค้างไว้ ปล่อยแล้วถอดเสียงทันที"
        case .toggle: "แตะครั้งแรกเริ่มฟัง แตะอีกครั้งเพื่อหยุดและถอดเสียง"
        }
    }
}
