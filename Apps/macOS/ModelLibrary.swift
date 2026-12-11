import Foundation
import Observation
import WaoCore
import WaoInference

/// Every model's files and which one is in use. The only owner of download state; views and dictation read it here.
@MainActor @Observable
final class ModelLibrary {
    private(set) var states: [SpeechModel: ModelState]
    private(set) var chosen: SpeechModel

    @ObservationIgnored private let downloaders: [SpeechModel: ModelDownloader]
    @ObservationIgnored private let choice = SpeechModelChoice()
    @ObservationIgnored private let transcriber: Transcriber

    init(transcriber: Transcriber) {
        self.transcriber = transcriber
        // A Mac app is not suspended, so an ordinary session finishes downloads; it resumes from the kept bytes
        // after a quit.
        let downloaders = Dictionary(uniqueKeysWithValues: SpeechModel.allCases.map { model in
            (model, ModelDownloader(store: ModelStore(directory: model.directory, manifest: model.manifest), configuration: .default))
        })
        self.downloaders = downloaders
        states = downloaders.mapValues { $0.store.state() }
        chosen = choice.model { downloaders[$0]!.store.hasDirectory }
        for (model, downloader) in downloaders {
            downloader.observe { [weak self] state in
                Task { @MainActor in self?.states[model] = state }
            }
        }
    }

    func state(_ model: SpeechModel) -> ModelState { states[model] ?? .missing }

    /// The chosen model, when its files are ready.
    var ready: Transcriber.Source? {
        guard case .ready(let directory) = state(chosen) else { return nil }
        return Transcriber.Source(model: chosen, directory: directory)
    }

    var hasAnyModel: Bool { states.values.contains { $0.isReady } }

    /// Takes effect from the next utterance. A model not on the Mac starts downloading.
    func choose(_ model: SpeechModel) {
        choice.chosen = model
        chosen = model
        switch state(model) {
        case .missing, .paused, .failed: download(model)
        case .downloading, .ready: break
        }
    }

    /// Starts, resumes or retries; whatever is on disk is kept.
    func download(_ model: SpeechModel) { downloaders[model]!.start() }

    func pause(_ model: SpeechModel) { downloaders[model]!.pause() }

    /// Cancels a download, or deletes the model from the Mac.
    func remove(_ model: SpeechModel) {
        downloaders[model]!.remove()
        Task { await transcriber.forget(model) }
    }
}
