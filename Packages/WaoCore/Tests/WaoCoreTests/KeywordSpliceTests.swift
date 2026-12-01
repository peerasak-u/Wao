import WaoCore
import XCTest

final class KeywordSpliceTests: XCTestCase {
    /// `[…]` marks what the engine's span covers.
    private func splice(_ marked: String, _ keyword: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        let scalars = Array(marked.unicodeScalars)
        let open = scalars.firstIndex(of: "[")!, close = scalars.firstIndex(of: "]")!
        let base = String(String.UnicodeScalarView(scalars.filter { $0 != "[" && $0 != "]" }))
        return KeywordSplice.apply([KeywordHit(text: keyword, span: open..<(close - 1))], to: base)
    }

    func testSpacesLatinKeywordsFromTheThaiAroundThem() {
        XCTAssertEqual(splice("เข้า[คอนเทนต์]ของสงฆ์", "content"), "เข้า content ของสงฆ์")
        XCTAssertEqual(splice("[คอนเทนต์]ของ", "content"), "content ของ")
        XCTAssertEqual(splice("เข้า[คอนเทนต์]", "content"), "เข้า content")
        XCTAssertEqual(splice("เข้า [คอนเทนต์] ของ", "content"), "เข้า content ของ", "no second space")
        XCTAssertEqual(splice("ใช้[ซีพลัสพลัส]ครับ", "C++"), "ใช้ C++ ครับ")
        XCTAssertEqual(splice("ไป[ฉะเชิงเซา]กัน", "ฉะเชิงเทรา"), "ไปฉะเชิงเทรากัน", "Thai keywords join the Thai around them")
        XCTAssertEqual(splice("(คำว่า [คอนเทนต์])", "content"), "(คำว่า content)", "punctuation stays against it")
    }

    /// The engine wrote "implementุกนโยบาย" here: its span took the ท of ทุก.
    func testGivesBackTheLetterAtTheEndThatBelongsToTheNextWord() {
        XCTAssertEqual(splice("ถ้า[อิมพลีเมนต์ท]ุกนโยบายหมด", "implement"), "ถ้า implement ทุกนโยบายหมด")
        XCTAssertEqual(splice("มาก[จีโอโพลิติกส์ก]็เปลี่ยนแปลง", "geopolitics"), "มาก geopolitics ก็เปลี่ยนแปลง")
        XCTAssertEqual(splice("คุมไม่[ดิจิทัลเน]ี่ยนะ", "digital"), "คุมไม่ digital เนี่ยนะ", "with its leading vowel")
        XCTAssertEqual(splice("ทั่ว[ล็อกอินน]ักโทษ", "login"), "ทั่ว login นักโทษ")
        XCTAssertEqual(splice("ใช้[คอนเทนต์เ]มืองไทย", "content"), "ใช้ content เมืองไทย", "a leading vowel alone")
        XCTAssertEqual(splice("ใช้[คอนเทนต์ถ้]าไม่", "content"), "ใช้ content ถ้าไม่", "a mark of the syllable inside the span")
    }

    func testTakesTheRestOfASilencedConsonant() {
        XCTAssertEqual(splice("เข้า[คอนเทนต]์ของ", "content"), "เข้า content ของ")
        XCTAssertEqual(splice("เข้า[คอนเทน]ต์ของ", "content"), "เข้า content ของ")
        XCTAssertEqual(splice("ใช้[ลินุ]กซ์ครับ", "Linux"), "ใช้ Linux ครับ")
        XCTAssertEqual(splice("ใช้[ลินุก]ซ์", "Linux"), "ใช้ Linux")
        XCTAssertEqual(splice("ทำ[คอนเทนต์]รถยนต์", "content"), "ทำ content รถยนต์", "not the next word's")
        XCTAssertEqual(splice("ทำ[คอนเทนต์]สงฆ์", "content"), "ทำ content สงฆ์")
    }

    func testLeavesTheWordBeforeWhole() {
        XCTAssertEqual(splice("ผมด[ูคอนเทนต์]ของ", "content"), "ผมดู content ของ", "the vowel stays with its consonant")
        XCTAssertEqual(splice("เข้าเ[นตเวิร์ก]ของ", "network"), "เข้า network ของ", "the leading vowel goes with its consonant")
    }

    func testAKeywordNeverGivesBackEverything() {
        XCTAssertEqual(splice("ก[ก]ิน", "X"), "ก X น")
    }

    func testInsertionsStayOutOfSyllables() {
        XCTAssertEqual(KeywordSplice.apply([KeywordHit(text: "GPU", span: 1..<1)], to: "ดูมัน"), "ดู GPU มัน")
        XCTAssertEqual(KeywordSplice.apply([KeywordHit(text: "GPU", span: 0..<0)], to: ""), "GPU")
    }

    func testSeveralKeywords() {
        let base = "ใช้จีพียูเอ็นวิเดียครับ"
        let gpu = Array(base.unicodeScalars).index(3, offsetBy: 0)..<9
        let hits = [KeywordHit(text: "Nvidia", span: 9..<19), KeywordHit(text: "GPU", span: gpu)]
        XCTAssertEqual(KeywordSplice.apply(hits, to: base), "ใช้ GPU Nvidia ครับ", "in text order, spaced from each other")
        XCTAssertEqual(KeywordSplice.apply(hits + [KeywordHit(text: "X", span: 5..<8)], to: base), "ใช้ GPU Nvidia ครับ", "an overlap is dropped")
    }

    func testIgnoresHitsItCannotPlace() {
        XCTAssertEqual(KeywordSplice.apply([KeywordHit(text: "X", span: nil), KeywordHit(text: "Y", span: 2..<99)], to: "ดี"), "ดี")
        XCTAssertEqual(KeywordSplice.apply([], to: "เข้าcontentของ"), "เข้าcontentของ", "nothing to write, nothing touched")
    }

    func testDecodesTheEnginesHits() throws {
        let json = #"[{"text":"Linux","spoken":"ลินุกซ์","start_s":1,"end_s":2,"score":0.9,"span":[3,10]},{"text":"a","start_s":0,"end_s":1,"score":0.8}]"#
        XCTAssertEqual(try JSONDecoder().decode([KeywordHit].self, from: Data(json.utf8)),
                       [KeywordHit(text: "Linux", spoken: "ลินุกซ์", score: 0.9, span: 3..<10), KeywordHit(text: "a", score: 0.8, span: nil)])
        XCTAssertNil(try JSONDecoder().decode(KeywordHit.self, from: Data(#"{"text":"a","score":1,"span":[5,2]}"#.utf8)).span)
    }
}
