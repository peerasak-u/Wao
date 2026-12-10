import WaoCore
@testable import WaoInference
import XCTest

final class TyphoonTests: XCTestCase {
    private func load(_ words: [String], threshold: Float? = nil) throws -> TyphoonTranscriber {
        try TyphoonTranscriber(modelDirectory: try Paths.typhoonDirectory(), lexicon: lexicon(words), threshold: threshold)
    }

    private func lexicon(_ words: [String]) -> Lexicon {
        VocabularyBook(groups: [VocabularyGroup(name: "", words: words)]).lexicon
    }

    private func sample(_ name: String) throws -> [Float] {
        try AudioFile.load16kMono(Paths.samples.appendingPathComponent("\(name).wav"))
    }

    func testAMissingModelIsAnErrorThatNamesWhatIsMissing() {
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try SpeechModel.typhoonEdge.load(from: nowhere, lexicon: lexicon([]))) {
            XCTAssertTrue(($0 as? TyphoonError)?.reason.contains("config.json") == true, "\($0)")
        }
    }

    func testEntriesBeyondTheEnginesLimitsAreLeftOut() {
        let long = String(repeating: "ก", count: 201)
        XCTAssertEqual(TyphoonTranscriber.accepted([KeywordEntry(text: "a"), KeywordEntry(text: long), KeywordEntry(text: "b", spoken: [long])]),
                       [KeywordEntry(text: "a")])
        let many = (0..<1500).map { KeywordEntry(text: "w\($0)", spoken: ["ก"]) }
        XCTAssertEqual(TyphoonTranscriber.accepted(many).count, 1000)
    }

    func testTranscribesTheSamples() throws {
        let transcriber = try load([])
        for name in ["greeting", "food", "thanks", "trip"] {
            let result = try transcriber.transcribe(try sample(name), language: .thaiEnglishMix)
            let expected = try String(contentsOf: Paths.samples.appendingPathComponent("\(name).txt"), encoding: .utf8)
            print(String(format: "typhoon %@: \"%@\" audio %.2fs, %.3fs (Mac)", name, result.text, result.audioSeconds, result.totalSeconds))
            let heard = Set(result.text), wanted = Set(expected)
            XCTAssertGreaterThan(Double(heard.intersection(wanted).count) / Double(wanted.count), 0.7, result.text)
            XCTAssertEqual(result.keywords, [])
            XCTAssertFalse(result.tokens.isEmpty)
        }
    }

    func testSilenceAndScrapsOfAudioAreNotErrors() throws {
        let transcriber = try load(["Linux"])
        for count in [0, 1, 1599, 1600, 16_000] {
            XCTAssertNoThrow(try transcriber.transcribe([Float](repeating: 0, count: count), language: .thaiEnglishMix), "\(count) samples")
        }
    }

    /// Thai speech (Kanya) saying ถ้าอิมพลีเมนต์ทุกนโยบายก็จะมีปัญหา: a keyword right against a syllable a careless splice cuts.
    func testKeywordsAreWrittenOnlyWhenTheyMayBe() throws {
        let audio = try AudioFile.load16kMono(Paths.fixtures.appendingPathComponent("keyword-implement.wav"))
        let plain = try load([]).transcribe(audio, language: .thaiEnglishMix).text
        let boosted = try load(["implement"])
        let result = try boosted.transcribe(audio, language: .thaiEnglishMix)
        print("typhoon implement: \"\(plain)\" -> \"\(result.text)\"")
        XCTAssertEqual(result.keywords, ["implement"])
        XCTAssertEqual(result.text, "ถ้า implement ทุกนโยบายก็จะมีปัญหา")
        XCTAssertEqual(try boosted.transcribe(audio, language: .thaiEnglishMix, decoding: .greedy).text, plain, "not in the preview")
        XCTAssertEqual(try boosted.transcribe(audio, language: .thai).text, plain, "not when only Thai is asked for")

        boosted.use(lexicon([]))
        XCTAssertEqual(try boosted.transcribe(audio, language: .thaiEnglishMix).text, plain, "the list changes without a reload")
        XCTAssertEqual(try load(["Kubernetes", "Photoshop"]).transcribe(audio, language: .thaiEnglishMix).text, plain, "words nobody said stay out")
    }

    func testASpokenFormIsWrittenAsItsWord() throws {
        let audio = try AudioFile.load16kMono(Paths.fixtures.appendingPathComponent("keyword-implement.wav"))
        let result = try load(["IMPL = อิมพลีเมน"]).transcribe(audio, language: .thaiEnglishMix)
        XCTAssertEqual(result.keywords, ["IMPL"], result.text)
        XCTAssertEqual(result.text, "ถ้า IMPL ทุกนโยบายก็จะมีปัญหา")
    }

    func testAPreviewAndAFinalTranscriptionMayOverlap() async throws {
        let transcriber = try load(["Redis"])
        let audio = try sample("food")
        let alone = try transcriber.transcribe(audio, language: .thaiEnglishMix).text
        let texts = try await withThrowingTaskGroup(of: String.self) { group in
            for i in 0..<6 {
                group.addTask { try transcriber.transcribe(audio, language: .thaiEnglishMix, decoding: i % 2 == 0 ? .greedy : .beam).text }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        XCTAssertEqual(texts, Array(repeating: alone, count: 6))
    }

    func testSwitchingModelsAndBackGivesTheSameText() throws {
        let typhoon = try Paths.typhoonDirectory()
        let openThaiEdge = try Paths.openThaiEdgeDirectory()
        let audio = try sample("greeting")
        func text(_ model: SpeechModel, _ directory: URL) throws -> String {
            try model.load(from: directory, lexicon: VocabularyBook.bundled.lexicon).transcribe(audio, language: .thaiEnglishMix, decoding: .beam).text
        }
        let before = try text(.typhoonEdge, typhoon)
        XCTAssertFalse(try text(.openThaiEdge, openThaiEdge).isEmpty)
        XCTAssertEqual(try text(.typhoonEdge, typhoon), before)
    }
}
