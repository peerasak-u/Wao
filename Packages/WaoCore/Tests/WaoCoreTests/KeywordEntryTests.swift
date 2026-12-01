import WaoCore
import XCTest

final class KeywordEntryTests: XCTestCase {
    func testSpokenFormsAreThai() {
        XCTAssertEqual(KeywordEntry(word: "Linux = ลินุกซ์ | ลีนุกซ์"), KeywordEntry(text: "Linux", spoken: ["ลินุกซ์", "ลีนุกซ์"]))
        XCTAssertEqual(KeywordEntry(word: "Linux=ลินุกซ์|"), KeywordEntry(text: "Linux", spoken: ["ลินุกซ์"]))
        for word in ["Linux", "E = mc2", "a=b", "=ลินุกซ์", "Linux =", "Next.js"] {
            XCTAssertEqual(KeywordEntry(word: word), KeywordEntry(text: word), "a plain word, as it always was")
        }
    }

    func testBookMergesTheFormsOfOneWord() {
        let book = VocabularyBook(groups: [
            VocabularyGroup(name: "a", words: ["Linux", "GPU"]),
            VocabularyGroup(name: "b", words: ["linux = ลินุกซ์", "Linux = ลินุกซ์ | ลีนุกซ์"]),
            VocabularyGroup(name: "c", isEnabled: false, words: ["Vercel = เวอร์เซล"]),
        ])
        XCTAssertEqual(book.entries, [KeywordEntry(text: "Linux", spoken: ["ลินุกซ์", "ลีนุกซ์"]), KeywordEntry(text: "GPU")])
        XCTAssertEqual(book.hotwords.words, ["Linux", "GPU"], "the other model never sees the spoken forms")
        XCTAssertEqual(book.lexicon.hotwords.words, ["Linux", "GPU"])
    }

    func testWithoutSpokenFormsTheHotwordsAreTheWords() {
        XCTAssertEqual(VocabularyBook.bundled.hotwords.words, VocabularyBook.bundled.effectiveWords)
    }

    func testImportKeepsSpokenForms() {
        let book = VocabularyBook(groups: [VocabularyGroup(name: "a", words: ["Linux"])])
        XCTAssertEqual(book.previewImport("Linux = ลินุกซ์ | ลีนุกซ์, GPU").added, ["Linux = ลินุกซ์ | ลีนุกซ์", "GPU"])
    }
}
