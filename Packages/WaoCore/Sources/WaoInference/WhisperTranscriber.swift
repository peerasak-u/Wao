import Foundation
import WaoCore
import whisper

public struct WhisperError: LocalizedError, Equatable {
    public let reason: String
    public var errorDescription: String? { "lomasub-open: \(reason)" }
}

/// lomasub-open (Whisper small, 4-bit) on whisper.cpp, on the CPU: Thai only, greedy for the live preview and beam
/// search for the final text, then the same text clean-up as the other models. Whisper takes no keyword list.
public final class WhisperTranscriber: SpeechRecognizer, @unchecked Sendable {
    public static let weights = "ggml-lomasub-open-q4_0.bin"
    /// Whisper reads 30 s windows; shorter audio is padded with silence, so anything under 0.1 s says nothing.
    static let minimumSamples = MelFeaturizer.sampleRate / 10
    static let beamSize: Int32 = 4

    private let context: OpaquePointer
    /// The preview and the final transcription overlap, and a state runs one at a time. Each decoding has its own,
    /// so the final text never waits for a preview.
    private let states: [Decoding: Slot]
    private let threads: Int32
    private let lock = NSLock()
    private var lexicon: Lexicon
    /// Every call encodes a whole 30 s window, seconds of CPU on a phone, so a final transcription stops a preview
    /// still running rather than share the cores with it. The preview loop ignores the error.
    private let finals = FinalCount()

    private final class FinalCount: @unchecked Sendable {
        private let lock = NSLock()
        private var running = 0
        var any: Bool { lock.withLock { running > 0 } }
        func begin() { lock.withLock { running += 1 } }
        func end() { lock.withLock { running -= 1 } }
    }

    private final class Slot: @unchecked Sendable {
        let state: OpaquePointer
        let lock = NSLock()
        init(_ state: OpaquePointer) { self.state = state }
    }

    public init(modelDirectory: URL, lexicon: Lexicon, threads: Int? = nil) throws {
        let path = modelDirectory.appendingPathComponent(Self.weights).path
        guard FileManager.default.fileExists(atPath: path) else { throw WhisperError(reason: "no \(Self.weights) in \(modelDirectory.path)") }
        Self.silenceLogs()
        var params = whisper_context_default_params()
        // The app transcribes while the keyboard's host app is in front, and iOS refuses GPU work from the background.
        params.use_gpu = false
        params.flash_attn = false
        guard let context = whisper_init_from_file_with_params_no_state(path, params) else {
            throw WhisperError(reason: "could not load \(Self.weights)")
        }
        var states: [Decoding: Slot] = [:]
        for decoding in Decoding.allCases {
            guard let state = whisper_init_state(context) else {
                states.values.forEach { whisper_free_state($0.state) }
                whisper_free(context)
                throw WhisperError(reason: "could not allocate a decoder state")
            }
            states[decoding] = Slot(state)
        }
        self.context = context
        self.states = states
        self.threads = Int32(threads ?? min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 2)))
        self.lexicon = lexicon
    }

    deinit {
        states.values.forEach { whisper_free_state($0.state) }
        whisper_free(context)
    }

    public func use(_ lexicon: Lexicon) {
        lock.withLock { self.lexicon = lexicon }
    }

    public func transcribe(_ audio: [Float], language: Language, decoding: Decoding = .beam) throws -> Transcription {
        let lexicon = lock.withLock { self.lexicon }
        let audioSeconds = Double(audio.count) / Double(MelFeaturizer.sampleRate)
        guard audio.count >= Self.minimumSamples else {
            return Transcription(text: "", tokens: [], audioSeconds: audioSeconds, featureSeconds: 0, encoderSeconds: 0, decoderSeconds: 0)
        }
        if decoding == .beam {
            finals.begin()
        }
        defer { if decoding == .beam { finals.end() } }
        let slot = states[decoding]!
        slot.lock.lock()
        defer { slot.lock.unlock() }

        var params = whisper_full_default_params(decoding == .beam ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY)
        params.n_threads = threads
        params.translate = false
        params.no_timestamps = true
        // Each 30 s window on its own, as lomasub advises, so one misheard window does not lead the next astray.
        params.no_context = true
        params.suppress_blank = true
        params.suppress_nst = true
        params.print_progress = false
        params.print_realtime = false
        params.print_timestamps = false
        params.print_special = false
        params.beam_search.beam_size = Self.beamSize
        if decoding == .greedy {
            params.abort_callback = { finals in Unmanaged<FinalCount>.fromOpaque(finals!).takeUnretainedValue().any }
            params.abort_callback_user_data = Unmanaged.passUnretained(finals).toOpaque()
        }
        let start = Date()
        // Thai either way: the model was trained on Thai and writes the odd English word in Latin itself.
        let status = "th".withCString { code in
            params.language = code
            return audio.withUnsafeBufferPointer { whisper_full_with_state(context, slot.state, params, $0.baseAddress, Int32($0.count)) }
        }
        let seconds = Date().timeIntervalSince(start)
        guard status == 0 else {
            throw WhisperError(reason: decoding == .greedy && finals.any ? "preview gave way" : "whisper_full failed (\(status))")
        }

        let eot = whisper_token_eot(context)
        var text = ""
        var tokens: [Int] = []
        for segment in 0..<whisper_full_n_segments_from_state(slot.state) {
            if let piece = whisper_full_get_segment_text_from_state(slot.state, segment) { text += String(cString: piece) }
            for i in 0..<whisper_full_n_tokens_from_state(slot.state, segment) {
                let token = whisper_full_get_token_id_from_state(slot.state, segment, i)
                if token < eot { tokens.append(Int(token)) }
            }
        }
        // whisper.cpp keeps one set of timings per context, not per state, so the split is unknown; all of it is
        // reported as encoder time, which is most of it.
        return Transcription(
            text: lexicon.cleanup(text.trimmingCharacters(in: .whitespacesAndNewlines)), tokens: tokens,
            audioSeconds: audioSeconds, featureSeconds: 0, encoderSeconds: seconds, decoderSeconds: 0)
    }

    private static let silence: Void = whisper_log_set({ _, _, _ in }, nil)

    /// whisper.cpp logs every load and run to stderr.
    private static func silenceLogs() { _ = silence }
}
