import Foundation
import WaoCore
import WaoTyphoon

public struct TyphoonError: LocalizedError, Equatable {
    public let reason: String
    public var errorDescription: String? { "Typhoon: \(reason)" }
}

/// Typhoon ASR Edge (33M, offline) on the typhoon-asr engine: a TDT transcript, into which the keywords of the
/// lexicon are written where the engine's verifier believes they were said. The engine also runs OpenThai2.1 ASR Edge,
/// a network of the same shape; its verifiers were fitted to Typhoon's weights, so that one writes no keywords.
public final class TyphoonTranscriber: SpeechRecognizer, @unchecked Sendable {
    /// Of the verifier's probability, for Thai and Latin keywords alike. On 570 TVSpeech clips with a 304-word list the
    /// shipped thresholds wrote 165 words nobody said, this one 48 and nearly as many of the right ones.
    static let threshold: Float = 0.8
    /// What the engine's own server accepts.
    static let maxForms = 2000
    static let maxFormLength = 200

    private let model: OpaquePointer
    private let threshold: Float
    private let keywords: Bool
    private let lock = NSLock()
    private var lexicon: Lexicon
    private let warmUp = DispatchQueue(label: "typhoon-warm-up", qos: .utility)

    public init(modelDirectory: URL, lexicon: Lexicon, threshold: Float? = nil, keywords: Bool = true) throws {
        self.threshold = threshold ?? Self.threshold
        self.keywords = keywords
        self.lexicon = lexicon
        let edge = modelDirectory.appendingPathComponent("edge").path
        var error: UnsafeMutablePointer<CChar>?
        guard let model = keywords ? wao_typhoon_load(edge, self.threshold, &error) : wao_typhoon_load_plain(edge, &error) else {
            throw Self.take(&error)
        }
        self.model = model
        use(lexicon)
    }

    deinit { wao_typhoon_free(model) }

    public func use(_ lexicon: Lexicon) {
        lock.withLock { self.lexicon = lexicon }
        guard keywords, let json = try? JSONEncoder().encode(Self.accepted(lexicon.entries)) else { return }
        // A list the engine refuses leaves the last one in place.
        _ = wao_typhoon_set_keywords(model, String(decoding: json, as: UTF8.self), nil)
        // Spelling the words in Thai takes the better part of a second, so it starts before anyone speaks. The block
        // holds `self`, so the model outlives it.
        warmUp.async { wao_typhoon_warm(self.model) }
    }

    public func transcribe(_ audio: [Float], language: Language, decoding: Decoding = .beam) throws -> Transcription {
        let lexicon = lock.withLock { self.lexicon }
        // As with the other model: no keywords in the live preview, nor when only Thai is asked for.
        let boost = keywords && decoding == .beam && language == .thaiEnglishMix
        var error: UnsafeMutablePointer<CChar>?
        guard let raw = wao_typhoon_transcribe(model, audio, audio.count, boost, &error) else { throw Self.take(&error) }
        defer { wao_typhoon_string_free(raw) }
        let output = try JSONDecoder().decode(Output.self, from: Data(String(cString: raw).utf8))
        return Transcription(
            text: lexicon.cleanup(KeywordSplice.apply(output.hits, to: output.base)), tokens: output.tokens,
            audioSeconds: Double(audio.count) / Double(MelFeaturizer.sampleRate),
            featureSeconds: output.feature_seconds, encoderSeconds: output.encoder_seconds,
            decoderSeconds: output.decoder_seconds + output.keyword_seconds, keywords: output.hits.map(\.text))
    }

    /// The entries within the engine's limits.
    static func accepted(_ entries: [KeywordEntry]) -> [KeywordEntry] {
        var forms = 0
        return entries.filter { entry in
            guard ([entry.text] + entry.spoken).allSatisfy({ !$0.isEmpty && $0.unicodeScalars.count <= maxFormLength }),
                  forms + 1 + entry.spoken.count <= maxForms else { return false }
            forms += 1 + entry.spoken.count
            return true
        }
    }

    private struct Output: Decodable {
        let base: String
        let hits: [KeywordHit]
        let tokens: [Int]
        let feature_seconds: Double
        let encoder_seconds: Double
        let decoder_seconds: Double
        let keyword_seconds: Double
    }

    private static func take(_ error: inout UnsafeMutablePointer<CChar>?) -> TyphoonError {
        defer { wao_typhoon_string_free(error) }
        return TyphoonError(reason: error.map { String(cString: $0) } ?? "unknown error")
    }
}
