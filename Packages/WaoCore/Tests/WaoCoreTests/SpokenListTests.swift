@testable import WaoInference
import XCTest

final class SpokenListTests: XCTestCase {
    func testNumbersWhatIsCountedOff() {
        for (said, printed) in [
            "วันนี้มีสามเรื่องข้อแรกส่งรายงานให้หัวหน้าข้อสองโทรหาลูกค้าข้อสามจองห้องประชุม":
                "วันนี้มีสามเรื่อง\n1. ส่งรายงานให้หัวหน้า\n2. โทรหาลูกค้า\n3. จองห้องประชุม",
            // People drop ข้อ along the way, and end with ข้อสุดท้าย.
            "ข้อแรกโทรหาลูกค้าสองส่งไฟล์ข้อสุดท้ายเก็บของ": "1. โทรหาลูกค้า\n2. ส่งไฟล์\n3. เก็บของ",
            "สิ่งที่ต้องทำมีดังนี้ข้อแรกซื้อไข่แล้วก็ข้อสองซื้อนมข้อสุดท้ายซื้อขนมปัง":
                "สิ่งที่ต้องทำมีดังนี้\n1. ซื้อไข่\n2. ซื้อนม\n3. ซื้อขนมปัง",
            "ข้อ 1 เปิดแอป ข้อ 2 เลือกรูป ข้อ 3 กดส่ง": "1. เปิดแอป\n2. เลือกรูป\n3. กดส่ง",
            // Amounts inside an item do not start another one.
            "ข้อแรกซื้อไข่สองแผงข้อสองซื้อนมสามกล่องข้อสามจ่ายค่าไฟสี่ร้อยบาท":
                "1. ซื้อไข่สองแผง\n2. ซื้อนมสามกล่อง\n3. จ่ายค่าไฟสี่ร้อยบาท",
        ] {
            XCTAssertEqual(SpokenList.format(said), printed)
        }
    }

    func testBulletsWhatIsDashed() {
        XCTAssertEqual(SpokenList.format("ของที่ต้องซื้อขีดกาแฟขีดนมขีดน้ำตาล"), "ของที่ต้องซื้อ\n• กาแฟ\n• นม\n• น้ำตาล")
        // Poopey's spellings of บุลเล็ต.
        XCTAssertEqual(SpokenList.format("บูลเล็ดปิดหน้าต่างบุญเล็ดล็อกประตู"), "• ปิดหน้าต่าง\n• ล็อกประตู")
    }

    func testShortInstructionsPreserveTheRecognizerSpelling() {
        for verb in ["ต่อ", "ตอก"] {
            let text = "วิธีทำไข่เจียวหนึ่ง\(verb)ไข่ข้อสองตีไข่ข้อสามทอดไข่ข้อสี่กินไข่"
            XCTAssertEqual(SpokenList.format(text), "วิธีทำไข่เจียว\n1. \(verb)ไข่\n2. ตีไข่\n3. ทอดไข่\n4. กินไข่")
        }
        for text in ["วิธีทำข้อสอบข้อหนึ่งยากข้อสองง่ายข้อสามพอไหว", "วิธีทำอาหารหนึ่งอย่างข้อสองข้อสาม"] {
            XCTAssertEqual(SpokenList.format(text), text)
        }
    }

    func testConversationWithAConditionAboutTheWholeList() {
        var result = Transcription(
            text: "ฟังนะจะสอนวิธีเลือกงานว่าจะอยู่หรือจะย้ายข้อแรกเลยหัวหน้าต้องดีข้อต่อมาเพื่อนร่วมงานดีไหมข้อสุดท้ายเงินดีไหมถ้ามันไม่ครบสองในสามข้อนี้ก็ย้ายซะ",
            tokens: [], audioSeconds: 10, featureSeconds: 0, encoderSeconds: 0, decoderSeconds: 0)
        result.formatSpokenLists()
        let expected = """
        ฟังนะจะสอนวิธีเลือกงานว่าจะอยู่หรือจะย้าย
        1. หัวหน้าต้องดี
        2. เพื่อนร่วมงานดีไหม
        3. เงินดีไหม
        ถ้ามันไม่ครบสองในสามข้อนี้ก็ย้ายซะ
        """
        XCTAssertEqual(result.text, expected)
        result.formatSpokenNumbers()
        XCTAssertEqual(result.text, expected)
    }

    func testPutsTheClosingRemarkOnItsOwnLine() {
        XCTAssertEqual(SpokenList.format("ฝากซื้อของหน่อยข้อแรกน้ำปลาข้อสองน้ำตาลทรายข้อสามไข่ไก่ขอบคุณนะ"),
                       "ฝากซื้อของหน่อย\n1. น้ำปลา\n2. น้ำตาลทราย\n3. ไข่ไก่\nขอบคุณนะ")
        XCTAssertEqual(SpokenList.format("ข้อแรกนัดทีมข้อสองส่งไฟล์ติดตรงไหนโทรมาได้เลย"), "1. นัดทีม\n2. ส่งไฟล์\nติดตรงไหนโทรมาได้เลย")
    }

    func testLeavesOtherTextAlone() {
        for text in [
            "", " ", "สวัสดีครับวันนี้อากาศดี", "ในสัญญาเช่าข้อหนึ่งกับข้อสองเราตกลงกันได้แล้วเหลือแค่เรื่องเงินประกัน",
            "ข้อสอบข้อแรกง่ายมากข้อสองพอไหวข้อสามเดาเอา", "ข้อแรกผ่านข้อสองยังไม่ผ่าน", "หมูขีดละสามสิบบาทกุ้งขีดละห้าสิบบาท",
            "วันแรกไปเชียงใหม่วันที่สองฝนตกทั้งวัน", "ข้อแรกเรื่องเงินก่อนเลยเดี๋ยวคุยกัน", "ซื้อไข่สองแผงนมสามกล่องแล้วก็ข้าวสารหนึ่งถุง",
            "1. ซื้อไข่\n2. ซื้อนม", "ข้อแรกซื้อไข่\nข้อสองซื้อนม",
            String(repeating: "ท", count: SpokenList.longest) + "ข้อแรกซื้อไข่ข้อสองซื้อนม",
        ] {
            XCTAssertEqual(SpokenList.format(text), text)
        }
    }

    /// The app has to read every text exactly as tools/spoken_lists/ship.py scored it.
    func testReadsLikeTheTrainingCode() throws {
        struct Reading: Decodable {
            let text: String, margin: Float, tags: String
        }
        let model = try XCTUnwrap(SpokenListModel.bundled())
        let lines = try String(contentsOf: Paths.fixtures.appendingPathComponent("spoken-lists.jsonl"), encoding: .utf8).split(separator: "\n")
        XCTAssertGreaterThan(lines.count, 50)
        for line in lines {
            let wanted = try JSONDecoder().decode(Reading.self, from: Data(line.utf8))
            let text = Array(wanted.text.unicodeScalars)
            let (margin, tags) = try XCTUnwrap(SpokenList.best(text, model(text)))
            XCTAssertEqual(margin, wanted.margin, accuracy: 0.05, wanted.text)
            XCTAssertEqual(tags.map { String($0.rawValue) }.joined(), wanted.tags, wanted.text)
        }
    }

    func testFormattingPreservesRecognizerMetadata() {
        var result = Transcription(text: "ข้อแรกเปิดแอปข้อสองกดบันทึก", tokens: [4, 2], audioSeconds: 5,
                                   featureSeconds: 0.1, encoderSeconds: 0.3, decoderSeconds: 0.2, keywords: ["แอป"])
        result.formatSpokenLists()
        XCTAssertEqual(result.text, "1. เปิดแอป\n2. กดบันทึก")
        XCTAssertEqual(result.tokens, [4, 2])
        XCTAssertEqual(result.keywords, ["แอป"])
        XCTAssertEqual(result.audioSeconds, 5)
        XCTAssertEqual(result.totalSeconds, 0.6, accuracy: 1e-6)
    }
}
