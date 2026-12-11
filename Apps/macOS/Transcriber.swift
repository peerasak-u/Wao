import Foundation
import WaoCore
import WaoInference

/// Keeps the chosen model loaded between utterances, and drops it after a while unused: a model costs hundreds of
/// MB, and a menu bar app stays running all day.
actor Transcriber {
    static let keepAlive: Duration = .seconds(10 * 60)

    /// A model that is ready on disk.
    struct Source: Equatable, Sendable {
        let model: SpeechModel
        let directory: URL
    }

    private var source: Source?
    private var recognizer: (any SpeechRecognizer)?
    private var loading: Task<any SpeechRecognizer, Error>?
    private var lexicon: Lexicon
    private var release: Task<Void, Never>?
    /// The last transcription handed to the recognizer, which runs one at a time: the next waits for it to finish.
    private var running: Task<Transcription, Error>?

    init(lexicon: Lexicon) {
        self.lexicon = lexicon
    }

    /// Starts loading while the user speaks, so the transcription does not wait for it.
    func prepare(_ source: Source) {
        Task { _ = try? await recognizer(for: source) }
    }

    func transcribe(_ audio: [Float], with source: Source, language: Language) async throws -> Transcription {
        try await run(audio, with: source, language: language, decoding: .beam, priority: .userInitiated)
    }

    /// A quick look at the words so far, while the user still speaks: greedy, and below the final transcription.
    func preview(_ audio: [Float], with source: Source, language: Language) async throws -> Transcription {
        try await run(audio, with: source, language: language, decoding: .greedy, priority: .utility)
    }

    private func run(_ audio: [Float], with source: Source, language: Language, decoding: Decoding,
                     priority: TaskPriority) async throws -> Transcription {
        let recognizer = try await recognizer(for: source)
        defer { armRelease() }
        let previous = running
        let task = Task.detached(priority: priority) {
            _ = await previous?.result
            return try recognizer.transcribe(audio, language: language, decoding: decoding)
        }
        running = task
        return try await task.value
    }

    /// Reaches the loaded model at once; a transcription already running keeps the words it started with.
    func use(_ lexicon: Lexicon) {
        self.lexicon = lexicon
        recognizer?.use(lexicon)
    }

    /// For a model deleted from the Mac.
    func forget(_ model: SpeechModel) {
        guard source?.model == model else { return }
        source = nil
        recognizer = nil
        loading = nil
    }

    private func recognizer(for source: Source) async throws -> any SpeechRecognizer {
        release?.cancel()
        if source != self.source {
            self.source = source
            recognizer = nil
            loading = nil
        }
        if let recognizer { return recognizer }
        let lexicon = lexicon
        let task = loading ?? Task.detached(priority: .userInitiated) {
            try source.model.load(from: source.directory, lexicon: lexicon)
        }
        loading = task
        do {
            let loaded = try await task.value
            if loading == task {
                loading = nil
                recognizer = loaded
                // The words may have changed while it loaded.
                loaded.use(self.lexicon)
            }
            armRelease()
            return loaded
        } catch {
            if loading == task { loading = nil }
            throw error
        }
    }

    private func armRelease() {
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(for: Self.keepAlive)
            guard !Task.isCancelled else { return }
            await self?.drop()
        }
    }

    private func drop() {
        recognizer = nil
        loading = nil
    }
}
