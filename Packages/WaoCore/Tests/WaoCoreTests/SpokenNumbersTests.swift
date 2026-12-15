@testable import WaoInference
import XCTest

final class SpokenNumbersTests: XCTestCase {
    func testAmountsAndTime() {
        for (input, expected) in [
            "ซื้อไข่สองแผงราคาเก้าสิบบาท": "ซื้อไข่ 2 แผงราคา 90 บาท",
            "ยอดหนึ่งหมื่นสองพันสามร้อยสี่สิบห้าบาท": "ยอด 12345 บาท",
            "สองล้านห้าแสนบาท": "2500000 บาท",
            "สิบล้านสองแสนยี่สิบเอ็ดบาท": "10200021 บาท",
            "ปีสองพันห้าร้อยหกสิบเก้า": "ปี 2569",
            "ตีห้า": "ตี 5",
            "บ่ายสามโมง": "บ่าย 3 โมง",
            "หนึ่งล้านห้าบาท": "1000005 บาท",
            "ยี่สิบเอ็ด": "21",
            "สิบห้านาที": "15 นาที",
            "สามจุดศูนย์ห้าเปอร์เซ็นต์": "3.05 เปอร์เซ็นต์",
            "หกโมงครึ่ง": "6 โมงครึ่ง",
            "ประชุมวันที่ยี่สิบสามตอนเก้าโมง": "ประชุมวันที่ 23 ตอน 9 โมง",
            "โทรเบอร์ศูนย์แปดหนึ่ง สองสามสี่ ห้าหกเจ็ดแปด": "โทรเบอร์ 0812345678",
            "รหัสศูนย์ศูนย์หนึ่งสอง": "รหัส 0012",
            "ของ ๒๕ บาท": "ของ 25 บาท",
            "1. ซื้อไข่สองแผง\n2. ซื้อหมูสามกิโล\nขอบคุณ": "1. ซื้อไข่ 2 แผง\n2. ซื้อหมู 3 กิโล\nขอบคุณ",
            "• น้ำสองขวด\n• กาแฟหนึ่งแก้ว": "• น้ำ 2 ขวด\n• กาแฟ 1 แก้ว",
        ] {
            XCTAssertEqual(SpokenNumbers.format(input), expected, input)
            XCTAssertEqual(SpokenNumbers.format(expected), expected)
        }
    }

    func testRatioStaysTogether() {
        for text in ["ถ้ามันไม่ครบสองในสามข้อนี้ก็ย้ายซะ", "หนึ่งในห้าคน", "ผ่านสาม ใน สี่ ข้อ", "สองส่วนสามแก้ว"] {
            XCTAssertEqual(SpokenNumbers.format(text), text)
        }
        XCTAssertEqual(SpokenNumbers.format("ผ่านสองในสามข้อได้เงินห้าร้อยบาท"), "ผ่านสองในสามข้อได้เงิน 500 บาท")
        XCTAssertEqual(SpokenNumbers.format("ส่งงานในสามวัน"), "ส่งงานใน 3 วัน")
    }

    func testAmbiguity() {
        for text in [
            "ข้อหนึ่งข้อสองข้อสาม", "ข้อที่หนึ่งข้อที่สองข้อที่สาม", "ร้อยเอ็ด", "สิบล้านล้านบาท",
            "", "ข้อแรกโทรหาลูกค้าสองส่งไฟล์ข้อสุดท้ายเก็บของ", "อีกอย่างหนึ่ง", "หนึ่งในทีม", "สามีสามารถทำได้",
            "ขอเวลาสองสามวัน", "ข่าวร้อยเอ็ด", "นัดกันวันเสาร์", "หน้าหนึ่งของหนังสือ", "ราคาแพงมาก",
            "โทรหาแม่ 0812345678", "ราคาเสื้อสามสี", "ชั้นสามารถเดินได้", "ห้องสามีฉัน", "วันที่ห้ามจอด",
            "เวลาเก้าอี้หัก", "เราสองคนละเรื่องกัน", "สองจุดชมวิว", "เบอร์หนึ่งในใจ", "ยี่สิบสิบบาท",
        ] {
            XCTAssertEqual(SpokenNumbers.format(text), text)
        }
    }

    func testOnlyTextChanges() {
        var result = Transcription(text: "น้ำสองขวด", tokens: [4], audioSeconds: 3, featureSeconds: 0.1,
                                   encoderSeconds: 0.2, decoderSeconds: 0.3, keywords: ["น้ำ"])
        result.formatSpokenNumbers()
        XCTAssertEqual(result.text, "น้ำ 2 ขวด")
        XCTAssertEqual(result.tokens, [4])
        XCTAssertEqual(result.keywords, ["น้ำ"])
        XCTAssertEqual(result.audioSeconds, 3)
    }
}
