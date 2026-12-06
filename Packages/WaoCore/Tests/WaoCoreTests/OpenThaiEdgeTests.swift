import WaoCore
@testable import WaoInference
import XCTest

/// OpenThai2.1 ASR Edge on Typhoon's engine, from the files the recipe makes out of iApp's .nemo.
final class OpenThaiEdgeTests: XCTestCase {
    private func load(_ words: [String] = []) throws -> any SpeechRecognizer {
        try SpeechModel.openThaiEdge.load(
            from: try Paths.openThaiEdgeDirectory(),
            lexicon: VocabularyBook(groups: [VocabularyGroup(name: "", words: words)]).lexicon)
    }

    func testAMissingModelIsAnErrorThatNamesWhatIsMissing() {
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try SpeechModel.openThaiEdge.load(from: nowhere, lexicon: VocabularyBook(groups: []).lexicon)) {
            XCTAssertTrue(($0 as? TyphoonError)?.reason.contains("config.json") == true, "\($0)")
        }
    }

    func testTranscribesTheSamples() throws {
        let transcriber = try load()
        for name in ["greeting", "food", "thanks", "trip"] {
            let audio = try AudioFile.load16kMono(Paths.samples.appendingPathComponent("\(name).wav"))
            let result = try transcriber.transcribe(audio, language: .thaiEnglishMix, decoding: .beam)
            let expected = try String(contentsOf: Paths.samples.appendingPathComponent("\(name).txt"), encoding: .utf8)
            print(String(format: "openthai-edge %@: \"%@\" audio %.2fs, %.3fs (Mac)", name, result.text, result.audioSeconds, result.totalSeconds))
            let heard = Set(result.text), wanted = Set(expected)
            XCTAssertGreaterThan(Double(heard.intersection(wanted).count) / Double(wanted.count), 0.7, result.text)
            XCTAssertFalse(result.tokens.isEmpty)
        }
    }

    /// Its verifiers would be Typhoon's, fitted to other weights, so a vocabulary writes nothing in.
    func testTheVocabularyWritesNoKeywords() throws {
        let audio = try AudioFile.load16kMono(Paths.fixtures.appendingPathComponent("keyword-implement.wav"))
        let result = try load(["Linux", "implement"]).transcribe(audio, language: .thaiEnglishMix, decoding: .beam)
        XCTAssertEqual(result.keywords, [])
        XCTAssertFalse(result.text.isEmpty)
    }

    func testSilenceAndScrapsOfAudioAreNotErrors() throws {
        let transcriber = try load()
        for count in [0, 1, 1599, 1600, 16_000] {
            XCTAssertNoThrow(try transcriber.transcribe([Float](repeating: 0, count: count), language: .thaiEnglishMix, decoding: .beam), "\(count) samples")
        }
    }
}
