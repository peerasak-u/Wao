import AppKit
import KeyboardShortcuts
import Observation
import WaoCore
import WaoInference

extension KeyboardShortcuts.Name {
    /// The talk key when its binding is `.shortcut`. No initial key: a new install starts on fn, and one from before
    /// has ⌥Space stored already.
    static let talk = Self("talk")
}

extension TalkKey {
    /// The key's ordinary shortcut, used when its binding is `.shortcut`.
    var shortcutName: KeyboardShortcuts.Name {
        switch self {
        case .main: .talk
        case .second: .polish
        }
    }

    fileprivate var bindingDefaultsKey: String {
        switch self {
        case .main: "talkBinding"
        case .second: "polishBinding"
        }
    }

    var title: String {
        switch self {
        case .main: "ปุ่มพูด"
        case .second: "ปุ่มเรียบเรียง"
        }
    }
}

/// Turns the talk key into text in the front app: feeds `TalkKeyMachine` and carries out its effects.
@MainActor @Observable
final class Dictation {
    enum Status: Equatable {
        case idle
        case recording
        case transcribing
        /// Waiting for the polisher; `raw` is shown above the pill.
        case polishing(raw: String, since: Date)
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
        case polish(PolishNotice)

        var text: String {
            switch self {
            case .copied: "คัดลอกแล้ว กด ⌘V"
            case .nothingHeard: "ไม่ได้ยินเสียงพูด"
            case .needsModel: "ยังไม่มีโมเดล เลือกได้ในตั้งค่า"
            case .needsMicrophone: "ต้องอนุญาตไมโครโฟนก่อน"
            case .failed(let reason): reason
            case .polish(let notice): notice.text
            }
        }

        var symbol: String {
            switch self {
            case .copied: "doc.on.clipboard"
            case .nothingHeard: "ear"
            case .needsModel: "square.and.arrow.down"
            case .needsMicrophone: "mic.slash"
            case .failed, .polish(.failed): "exclamationmark.triangle"
            case .polish(.needsSetup): "gearshape"
            case .polish(.timedOut): "clock"
            }
        }
    }

    private(set) var status = Status.idle
    /// The app the text goes into: the one in front when the recording started, then when it stopped.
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

    var bindings: TalkBindings {
        didSet {
            for key in TalkKey.allCases {
                UserDefaults.standard.set(try? JSONEncoder().encode(bindings[key]), forKey: key.bindingDefaultsKey)
            }
            listenForTalkKeys()
        }
    }

    /// While settings records a new talk key, neither key starts dictation.
    var keysPaused = false {
        didSet { listenForTalkKeys() }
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

    private var machine: TalkKeyMachine {
        didSet { listenForEscape(machine.wantsEscape) }
    }
    @ObservationIgnored private var recorder = Recorder()
    @ObservationIgnored private let transcriber: Transcriber
    @ObservationIgnored private let library: ModelLibrary
    @ObservationIgnored private let microphones: Microphones
    @ObservationIgnored private var escape: Task<Void, Never>?
    @ObservationIgnored private var backToIdle: Task<Void, Never>?
    @ObservationIgnored private var preview: Task<Void, Never>?
    @ObservationIgnored private var polishing: Task<Void, Never>?
    @ObservationIgnored private let polisher: Polisher
    @ObservationIgnored private let chordMonitor = ChordMonitor()
    /// Asks the app to show settings, for a notice the user can only fix there.
    @ObservationIgnored var openSettings: (SettingsPane) -> Void = { _ in }

    init(transcriber: Transcriber, library: ModelLibrary, microphones: Microphones, polisher: Polisher) {
        self.transcriber = transcriber
        self.library = library
        self.microphones = microphones
        self.polisher = polisher
        let defaults = UserDefaults.standard
        bindings = TalkBindings.stored({ defaults.data(forKey: $0.bindingDefaultsKey) },
                                       hasStoredTalkShortcut: KeyboardShortcuts.storedNames.contains(.talk))
        let activation = defaults.string(forKey: Self.activationKey).flatMap(TalkActivation.init) ?? .standard
        self.activation = activation
        language = defaults.string(forKey: Self.languageKey).flatMap(Language.init) ?? .thaiEnglishMix
        machine = TalkKeyMachine(activation: activation, polishOnMainKey: polisher.settings.alwaysPolish)
        listen(to: recorder)
        for key in TalkKey.allCases {
            KeyboardShortcuts.onKeyDown(for: key.shortcutName) { [weak self] in self?.handle(.keyDown(key, at: Date())) }
            KeyboardShortcuts.onKeyUp(for: key.shortcutName) { [weak self] in self?.handle(.keyUp(key, at: Date())) }
        }
        polisher.onAlwaysPolishChange = { [weak self] in self?.machine.polishOnMainKey = $0 }
        chordMonitor.onInput = { [weak self] in self?.handle($0) }
        listenForTalkKeys()
    }

    /// The key as settings shows it.
    func title(of key: TalkKey) -> String {
        switch bindings[key] {
        case .modifiers(let chord): Modifier.title(chord)
        case .shortcut: KeyboardShortcuts.getShortcut(for: key.shortcutName)?.description ?? "ไม่ได้ตั้ง"
        }
    }

    private func listenForTalkKeys() {
        let chords = keysPaused ? [:] : bindings.chords
        chordMonitor.chords = chords
        for key in TalkKey.allCases {
            if !keysPaused, bindings[key] == .shortcut {
                KeyboardShortcuts.enable(key.shortcutName)
            } else {
                KeyboardShortcuts.disable(key.shortcutName)
            }
        }
        // Without Accessibility a modifier key is never heard, so the dictation that would ask can never come.
        if !chords.isEmpty { askForAccessibilityOnce() }
    }

    var isRecording: Bool { status == .recording }
    /// Shown as ✦ on the pill.
    var willPolish: Bool { machine.willPolish }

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
        let waited = if case .polishing = machine.phase { true } else { false }
        for effect in machine.handle(input) {
            apply(effect, afterPolishing: waited)
        }
    }

    private func apply(_ effect: TalkEffect, afterPolishing waited: Bool) {
        switch effect {
        case .startRecording: start()
        case .stopAndTranscribe: finish()
        case .discardRecording:
            stopPreviews()
            _ = recorder.stop()
            level = 0
            status = .idle
        case .startPolishing(let raw):
            startPolishing(raw)
        case .cancelPolishing:
            polishing?.cancel()
            polishing = nil
        case .deliver(let text, let notice):
            // After a wait the user may have moved on: ⌘V only into the app they were in.
            deliver(text, notice: notice, onlyInto: waited ? frontApp : nil)
        }
    }

    private func startPolishing(_ raw: String) {
        guard polisher.isReady else { return handle(.polishFinished(.fellBack(.notConfigured))) }
        status = .polishing(raw: raw, since: Date())
        polishing = Task {
            let outcome = await polisher.polish(raw)
            // Cancelled means Esc, which already pasted; the machine may be polishing the next dictation by now.
            guard !Task.isCancelled else { return }
            polishing = nil
            handle(.polishFinished(outcome))
        }
    }

    private func deliver(_ text: String, notice: PolishNotice?, onlyInto app: NSRunningApplication?) {
        Task {
            if await Paster.deliver(text, onlyInto: app) == .copied {
                show(.copied)
            } else if let notice {
                show(.polish(notice))
                guard notice == .needsSetup else { return }
                // Settings come forward only once the front app has taken its ⌘V.
                try? await Task.sleep(for: .milliseconds(500))
                openSettings(.polish)
            } else {
                linger(.pasted, for: .seconds(1))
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
        level = 0
        frontApp = Paster.lastFront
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
        let reading: Duration = switch notice {
        case .copied, .polish: .seconds(3)
        default: .seconds(2.5)
        }
        linger(.notice(notice), for: reading)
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

    /// Esc belongs to the front app except while the machine has a use for it.
    private func listenForEscape(_ wanted: Bool) {
        guard wanted != (escape != nil) else { return }
        escape?.cancel()
        escape = wanted ? Task { [weak self] in
            for await event in KeyboardShortcuts.events(for: .init(.escape)) where event == .keyDown {
                self?.handle(.cancel)
            }
        } : nil
    }

    /// Pasting and a modifier talk key need Accessibility; the system asks once, at the first dictation or for a
    /// modifier key, and settings can ask again.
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
