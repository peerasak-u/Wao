import WaoCore
@testable import WaoInference
import XCTest

/// Paxa PoopeyASR-50M from the graph in the app and the weights downloaded from Paxa.
final class PoopeyTests: XCTestCase {
    private func load(cleanup: TextCleanup? = nil) throws -> any SpeechRecognizer {
        let lexicon = VocabularyBook(groups: []).lexicon
        return try SpeechModel.poopey.load(
            from: try Paths.poopeyDirectory(), lexicon: cleanup.map { Lexicon(entries: [], cleanup: $0) } ?? lexicon)
    }

    func testAMissingModelIsAnErrorThatNamesWhatIsMissing() {
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try SpeechModel.poopey.load(from: nowhere, lexicon: VocabularyBook(groups: []).lexicon)) {
            XCTAssertTrue("\($0)".contains("config.json"), "\($0)")
        }
    }

    /// What Paxa's own onnx_transcribe.py writes for each clip, character for character.
    func testWritesWhatPaxasOwnRunnerWrites() throws {
        let transcriber = try load(cleanup: TextCleanup.none)
        let expected = [
            Paths.samples.appendingPathComponent("greeting.wav"): "สวัสดีครับวันนี้อากาศดีมาก",
            Paths.samples.appendingPathComponent("food.wav"): "ฉันอยากไปกินข้าวที่ร้านอาหารทายใกล้บ้าน",
            Paths.samples.appendingPathComponent("thanks.wav"): "ขอบคุณ",
            Paths.samples.appendingPathComponent("trip.wav"): "พรุ่งนี้เราจะไปเที่ยวทะเลกับครอบครัว",
            Paths.fixtures.appendingPathComponent("keyword-implement.wav"): "ถ้าimplementทุกนโยบายก็จะมีปัญหา",
        ]
        for (url, text) in expected {
            let result = try transcriber.transcribe(try AudioFile.load16kMono(url), language: .thaiEnglishMix, decoding: .beam)
            print(String(format: "poopey %@: \"%@\" audio %.2fs, %.3fs (Mac)", url.lastPathComponent, result.text, result.audioSeconds, result.totalSeconds))
            XCTAssertEqual(result.text, text, url.lastPathComponent)
        }
    }

    /// The model runs Latin words into the Thai around them; the app's clean-up spaces them out.
    func testTheCleanUpSpacesEnglishWords() throws {
        let audio = try AudioFile.load16kMono(Paths.fixtures.appendingPathComponent("keyword-implement.wav"))
        let result = try load().transcribe(audio, language: .thaiEnglishMix, decoding: .beam)
        XCTAssertEqual(result.text, "ถ้า implement ทุกนโยบายก็จะมีปัญหา")
        XCTAssertEqual(result.keywords, [])
    }

    func testAPauseAfterAnyLongStretchIsTranscribedPieceByPiece() throws {
        let clip = try AudioFile.load16kMono(Paths.samples.appendingPathComponent("trip.wav"))
        let gap = [Float](repeating: 0, count: 16_000)
        let long = Array(repeatElement(clip + gap, count: 12).joined())
        let result = try load().transcribe(long, language: .thaiEnglishMix, decoding: .beam)
        XCTAssertGreaterThan(result.audioSeconds, 45)
        XCTAssertEqual(result.text.components(separatedBy: "ครอบครัว").count - 1, 12, result.text)
    }

    func testSilenceAndScrapsOfAudioAreNotErrors() throws {
        let transcriber = try load()
        for count in [0, 1, 159, 160, 320, 1600, 16_000] {
            XCTAssertNoThrow(try transcriber.transcribe([Float](repeating: 0, count: count), language: .thaiEnglishMix, decoding: .beam), "\(count) samples")
        }
    }

    /// Pieces of at most 30 s, each cut at its quietest tenth of a second 15 to 30 s in.
    func testLongAudioIsCutAtItsQuietestPoint() {
        var audio = [Float](repeating: 0.5, count: 70 * 16_000)
        for i in (20 * 16_000)..<(20 * 16_000 + 1600) { audio[i] = 0 }
        let cuts = PoopeyTranscriber.cutPoints(audio)
        XCTAssertEqual(cuts.first, 0)
        XCTAssertEqual(cuts.last, audio.count)
        XCTAssertEqual(cuts[1], 20 * 16_000 + 800)
        XCTAssertTrue(zip(cuts, cuts.dropFirst()).allSatisfy { $1 - $0 <= 30 * 16_000 })
        XCTAssertEqual(PoopeyTranscriber.cutPoints([Float](repeating: 0, count: 30 * 16_000)), [0, 30 * 16_000])
    }
}
