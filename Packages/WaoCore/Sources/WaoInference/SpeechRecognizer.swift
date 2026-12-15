import Foundation
import WaoCore

public struct Transcription: Equatable, Sendable {
    public private(set) var text: String
    public let tokens: [Int]
    public let audioSeconds: Double
    public let featureSeconds: Double
    public let encoderSeconds: Double
    public let decoderSeconds: Double
    /// The vocabulary words the recognizer wrote in on purpose, where it knows.
    public var keywords: [String] = []

    public mutating func formatSpokenLists() {
        text = SpokenList.format(text)
    }

    public mutating func formatSpokenNumbers() {
        text = SpokenNumbers.format(text)
    }

    public var totalSeconds: Double { featureSeconds + encoderSeconds + decoderSeconds }
}

public enum Decoding: String, Sendable, CaseIterable {
    /// The cheapest; for the live preview.
    case greedy
    /// The final transcription, where a recognizer may take longer and write in words from the vocabulary.
    case beam
}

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
