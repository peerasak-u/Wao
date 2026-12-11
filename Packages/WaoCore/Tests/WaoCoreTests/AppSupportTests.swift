@testable import WaoCore
@testable import WaoInference
import XCTest

final class AppSupportTests: XCTestCase {
    func testModelsAndVocabularyLiveInTheAppsFolder() {
        #if os(macOS)
        XCTAssertEqual(AppSupport.directory, URL.applicationSupportDirectory.appending(path: "Wao", directoryHint: .isDirectory),
                       "every Mac app shares Application Support, so Wao keeps to its own folder")
        #else
        XCTAssertEqual(AppSupport.directory, URL.applicationSupportDirectory, "phones keep the models they downloaded")
        #endif
        XCTAssertEqual(SpeechModel.models.deletingLastPathComponent().standardizedFileURL, AppSupport.directory.standardizedFileURL)
        XCTAssertEqual(SpeechModel.poopey.directory.path, AppSupport.directory.path + "/Models/paxa-poopeyasr-50m")
        XCTAssertEqual(VocabularyStore.url.path, AppSupport.directory.path + "/vocabulary.json")
    }

    func testTheVocabularyRoundTripsAndStartsFromTheBundledBook() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/vocabulary.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertEqual(VocabularyStore.load(from: url).effectiveWords, VocabularyBook.bundled.effectiveWords)
        let book = VocabularyBook(groups: [VocabularyGroup(name: "งาน", words: ["Wao", "Typhoon"])])
        try VocabularyStore.save(book, to: url)
        XCTAssertEqual(VocabularyStore.load(from: url), book)
    }
}
