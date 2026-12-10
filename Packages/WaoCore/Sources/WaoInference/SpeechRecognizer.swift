import Foundation
import WaoCore

/// A loaded speech model. Calls may come from several threads: the live preview and the final transcription overlap.
public protocol SpeechRecognizer: AnyObject, Sendable {
    /// `audio` is 16 kHz mono in [-1, 1).
    func transcribe(_ audio: [Float], language: Language, decoding: Decoding) throws -> Transcription
    /// Takes effect from the next `transcribe`; one already running keeps the words it started with.
    func use(_ lexicon: Lexicon)
}

extension SpeechModel {
    /// Loads the model that `ModelStore` made ready in `directory`.
    public func load(from directory: URL, lexicon: Lexicon) throws -> any SpeechRecognizer {
        switch self {
        case .openThai:
            try Transcriber(modelDirectory: directory, threads: 1, hotwords: lexicon.hotwords, cleanup: lexicon.cleanup)
        case .typhoonEdge:
            try TyphoonTranscriber(modelDirectory: directory, lexicon: lexicon)
        case .openThaiEdge:
            try TyphoonTranscriber(modelDirectory: directory, lexicon: lexicon, keywords: false)
        case .lomasubOpen:
            try WhisperTranscriber(modelDirectory: directory, lexicon: lexicon)
        case .poopey:
            try PoopeyTranscriber(modelDirectory: directory, lexicon: lexicon)
        }
    }
}
