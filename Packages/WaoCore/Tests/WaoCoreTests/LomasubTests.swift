import WaoCore
@testable import WaoInference
import XCTest

final class LomasubTests: XCTestCase {
    private func load() throws -> any SpeechRecognizer {
        try SpeechModel.lomasubOpen.load(from: try Paths.lomasubDirectory(), lexicon: VocabularyBook(groups: []).lexicon)
    }

    func testAMissingModelIsAnErrorThatNamesWhatIsMissing() {
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try SpeechModel.lomasubOpen.load(from: nowhere, lexicon: VocabularyBook(groups: []).lexicon)) {
            XCTAssertTrue(($0 as? WhisperError)?.reason.contains("ggml-lomasub-open-q4_0.bin") == true, "\($0)")
        }
    }

    func testTranscribesTheSamples() throws {
        let transcriber = try load()
        for name in ["greeting", "food", "thanks", "trip"] {
            let audio = try AudioFile.load16kMono(Paths.samples.appendingPathComponent("\(name).wav"))
            let expected = try String(contentsOf: Paths.samples.appendingPathComponent("\(name).txt"), encoding: .utf8)
            for decoding in Decoding.allCases {
                let result = try transcriber.transcribe(audio, language: .thaiEnglishMix, decoding: decoding)
                print(String(format: "lomasub %@ %@: \"%@\" audio %.2fs, %.3fs (Mac)", name, decoding.rawValue, result.text, result.audioSeconds, result.totalSeconds))
                let heard = Set(result.text), wanted = Set(expected)
                XCTAssertGreaterThan(Double(heard.intersection(wanted).count) / Double(wanted.count), 0.7, result.text)
                XCTAssertFalse(result.tokens.isEmpty)
            }
        }
    }

    func testSilenceAndScrapsOfAudioAreNotErrors() throws {
        let transcriber = try load()
        for count in [0, 1, 1599, 1600, 16_000] {
            XCTAssertNoThrow(try transcriber.transcribe([Float](repeating: 0, count: count), language: .thaiEnglishMix, decoding: .beam), "\(count) samples")
        }
    }

    /// The live preview and the final transcription run at the same time on one loaded model; a preview may give
    /// way to the final one, which is never disturbed.
    func testPreviewAndFinalMayOverlap() throws {
        let transcriber = try load()
        let audio = try AudioFile.load16kMono(Paths.samples.appendingPathComponent("greeting.wav"))
        let alone = try transcriber.transcribe(audio, language: .thai, decoding: .beam).text
        var finals: [String] = []
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 4) { i in
            if i.isMultiple(of: 2) {
                let text = (try? transcriber.transcribe(audio, language: .thai, decoding: .beam).text) ?? "failed"
                lock.withLock { finals.append(text) }
            } else {
                _ = try? transcriber.transcribe(audio, language: .thai, decoding: .greedy)
            }
        }
        XCTAssertEqual(finals, [alone, alone])
    }

    func testAPreviewGivesWayToTheFinalTranscription() throws {
        let transcriber = try load()
        let audio = try AudioFile.load16kMono(Paths.samples.appendingPathComponent("food.wav"))
        var preview: Result<Transcription, Error>?
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            preview = Result { try transcriber.transcribe(audio, language: .thai, decoding: .greedy) }
            done.signal()
        }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertFalse(try transcriber.transcribe(audio, language: .thai, decoding: .beam).text.isEmpty)
        done.wait()
        XCTAssertThrowsError(try preview!.get()) { XCTAssertEqual(($0 as? WhisperError)?.reason, "preview gave way") }
    }
}
