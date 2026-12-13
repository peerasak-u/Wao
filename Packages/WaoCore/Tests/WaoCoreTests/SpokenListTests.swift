@testable import WaoInference
import XCTest

final class SpokenListTests: XCTestCase {
    func testMixedMarkersWithAndWithoutSpaces() {
        let cases = [
            ("ข้อ 1 ซื้อไข่ ข้อ 2 ซื้อนม 3 ซื้อข้าว", "1. ซื้อไข่\n2. ซื้อนม\n3. ซื้อข้าว"),
            ("ข้อหนึ่งส่งรายงานสองจองห้องข้อสามยืนยันเวลา", "1. ส่งรายงาน\n2. จองห้อง\n3. ยืนยันเวลา"),
            ("ข้อแรกโทรหาลูกค้าสองส่งไฟล์ข้อสุดท้ายเก็บของ", "1. โทรหาลูกค้า\n2. ส่งไฟล์\n3. เก็บของ"),
            ("ข้อแรกเปิดแอปข้อสุดท้ายกดบันทึก", "1. เปิดแอป\n2. กดบันทึก"),
            ("ข้อแรกเก็บห้องสองซักผ้าสามรีดผ้า", "1. เก็บห้อง\n2. ซักผ้า\n3. รีดผ้า"),
            ("ข้อ ๑ ซื้อไข่ ข้อ ๒ ซื้อนม ๓ ซื้อข้าว", "1. ซื้อไข่\n2. ซื้อนม\n3. ซื้อข้าว")
        ]
        for (input, output) in cases {
            XCTAssertEqual(SpokenList.format(input), output, input)
            XCTAssertEqual(SpokenList.format(output), output)
        }
    }

    func testNounPhrasesAndParallelActions() {
        XCTAssertEqual(SpokenList.format("ข้อแรกเสื้อสีฟ้าสองรองเท้าสีแดงสามกระเป๋าสีเขียว"),
                       "1. เสื้อสีฟ้า\n2. รองเท้าสีแดง\n3. กระเป๋าสีเขียว")
        XCTAssertEqual(SpokenList.format("มีสามอย่างหนึ่งกระเป๋าสตางค์สองกุญแจบ้านสามโทรศัพท์มือถือ"),
                       "มีสามอย่าง\n1. กระเป๋าสตางค์\n2. กุญแจบ้าน\n3. โทรศัพท์มือถือ")
        XCTAssertEqual(SpokenList.format("ข้อแรกส่งเอกสารข้อสองเก็บของข้อสุดท้ายกลับบ้าน"),
                       "1. ส่งเอกสาร\n2. เก็บของ\n3. กลับบ้าน")
    }

    func testMixedStatementWithNoLeadingVerb() {
        XCTAssertEqual(SpokenList.format("ข้อหนึ่งค่าเช่าห้องเก้าพันบาทข้อสองค่าไฟจ่ายไปหนึ่งพันสองร้อยบาทสามค่าเน็ตห้าร้อยเก้าสิบเก้า"),
                       "1. ค่าเช่าห้องเก้าพันบาท\n2. ค่าไฟจ่ายไปหนึ่งพันสองร้อยบาท\n3. ค่าเน็ตห้าร้อยเก้าสิบเก้า")
    }

    func testIntroClosingAndBullets() {
        XCTAssertEqual(SpokenList.format("มีสามข้อข้อแรกเปิดแอปข้อถัดไปเลือกไฟล์ข้อสุดท้ายกดส่งข้อความขอบคุณครับ"),
                       "มีสามข้อ\n1. เปิดแอป\n2. เลือกไฟล์\n3. กดส่งข้อความ\nขอบคุณครับ")
        XCTAssertEqual(SpokenList.format("มีดังนี้ขีดกาแฟขีดนมขีดน้ำตาล"), "มีดังนี้\n• กาแฟ\n• นม\n• น้ำตาล")
        XCTAssertEqual(SpokenList.format("ข้อแรกคือซื้อไข่ข้อสองซื้อนมแล้วก็ข้อสุดท้ายซื้อขนมปัง"),
                       "1. ซื้อไข่\n2. ซื้อนม\n3. ซื้อขนมปัง")
    }

    func testKeepAmountsAndCompleteThaiCharacters() {
        for body in ["ซื้อไข่สามโหล", "จ่ายสามร้อยบาท", "โทรหาแม่สามีตอนเย็น", "โทรหาลูกค้าสามารถโทรได้เลย"] {
            let input = "ข้อแรกส่งรายงานข้อสอง" + body
            XCTAssertEqual(SpokenList.format(input), "1. ส่งรายงาน\n2. " + body)
        }
        XCTAssertEqual(SpokenList.format("ข้อแรกซื้อไข่สองฟองข้อสุดท้ายจ่ายเงิน"), "1. ซื้อไข่สองฟอง\n2. จ่ายเงิน")
    }

    func testLeaveReferencesAndUnclearBoundariesAlone() {
        for input in [
            "  อ่านข้อแรกกับข้อสุดท้ายอีกที  ", "ข้อหนึ่งถูกข้อสองผิดข้อสามถูก", "ข้อแรกซื้อไข่ข้อสามซื้อนม",
            "ข้อหนึ่งได้สิบคะแนนข้อสองได้ห้าคะแนนข้อสามยังทำไม่เสร็จ",
            "ข้อสองสามารถทำได้สามครั้ง", "ข้อแรกไปตลาดข้อสอง", "ซื้อของมีดังนี้นมไข่ขนมปัง",
            "หมูสองขีดกุ้งสามขีดเท่าไหร่", "เหนือขีดจำกัดของเครื่องไปแล้วขีดแบตก็เหลือน้อย",
            "ข้อแรกซื้อไข่\nข้อสองซื้อนม", String(repeating: "ท", count: 4_001) + "ข้อแรกซื้อไข่ข้อสองซื้อนม"
        ] {
            XCTAssertEqual(Array(SpokenList.format(input).utf8), Array(input.utf8), input)
        }
    }

    func testReferencesAndRestartsInsideNumberedLists() {
        XCTAssertEqual(SpokenList.format("ข้อแรกเปิดแอปข้อสองเลือกรูปตัวที่สองข้อสามกดบันทึก"),
                       "1. เปิดแอป\n2. เลือกรูปตัวที่สอง\n3. กดบันทึก")
        for cue in ["ข้อสองข้อสอง", "ข้อสามเอ้ยข้อสอง", "ข้อสามเอยข้อสอง"] {
            XCTAssertEqual(SpokenList.format("ข้อแรกเปิดแอป" + cue + "เลือกรูปข้อสามกดบันทึก"),
                           "1. เปิดแอป\n2. เลือกรูป\n3. กดบันทึก")
        }
        for ambiguous in [
            "ข้อแรกเปิดแอปข้อสองเลือกรูปเอ้ยข้อสองเลือกวิดีโอข้อสามกดบันทึก",
            "ข้อแรกเปิดแอปอย่างที่สองเลือกรูปข้อสองกดบันทึกข้อสามส่งให้แม่"
        ] {
            XCTAssertEqual(SpokenList.format(ambiguous), ambiguous)
        }
    }

    func testRepeatedBulletCues() {
        XCTAssertEqual(SpokenList.format("บูลเล็ดปิดหน้าต่างบุญเล็ดล็อกประตู"), "• ปิดหน้าต่าง\n• ล็อกประตู")
        XCTAssertEqual(SpokenList.format("บุลเล็ตพอยต์ซื้อนมบุลเล็ตพอยต์จ่ายค่าไฟ"), "• ซื้อนม\n• จ่ายค่าไฟ")
        XCTAssertEqual(SpokenList.format("บูลเล็ดกรอกชื่อบุญเล็ดกรอกอีเมล"), "• กรอกชื่อ\n• กรอกอีเมล")
        for input in [
            "แดชบอร์ดของเก่ากับแดสบอร์ดของใหม่", "ใส่ขีดคั่นกลางแล้วใส่ขีดอีกที",
            "ดอกจันทร์กะพ้อหน้าบ้านกับดอกจันทร์กะพ้อหน้าวัด", "ระบบลิฟต์เก่ากับระบบลิฟต์ใหม่",
            "ขีดหมูขีดปลาแดชเครื่องดื่ม"
        ] {
            XCTAssertEqual(SpokenList.format(input), input)
        }
    }

    func testClosingQuestionsAndEmbeddedRequests() {
        for remark in ["ติดตรงไหนโทรมาได้เลย", "ครบหรือยังครับ", "ที่เหลือไว้พรุ่งนี้"] {
            XCTAssertEqual(SpokenList.format("ข้อแรกนัดทีมข้อสองส่งไฟล์" + remark),
                           "1. นัดทีม\n2. ส่งไฟล์\n" + remark)
        }
        for body in ["นัดประชุมพรุ่งนี้บ่ายสามโมงที่บริษัทครับ", "ขอให้ช่วยทำให้หน่อยนะ", "ส่งไฟล์ให้เสร็จแล้วกลับบ้าน"] {
            XCTAssertEqual(SpokenList.format("ข้อแรกไปตลาดข้อสอง" + body), "1. ไปตลาด\n2. " + body)
        }
    }

    func testNumbersAndAdjectivesInsideItems() {
        for body in ["สรุปสามโครงการให้หัวหน้า", "อัปโหลด 3 ไฟล์", "ซื้อชาสามครับ", "ส่งไฟล์สุดท้ายให้ลูกค้า",
                     "ส่งข้อความขอบคุณครับให้ลูกค้า", "ซื้อดอกไม้สามดอก", "ทำภาพสามมิติ", "ส่งไปสามสาขา"] {
            let input = "ข้อแรกตรวจงานข้อสอง" + body
            let output = SpokenList.format(input)
            XCTAssertTrue(output == input || output == "1. ตรวจงาน\n2. " + body, output)
        }
        let flowers = "ข้อแรกซื้อดอกไม้สองดอกข้อสุดท้ายส่งพัสดุ"
        XCTAssertEqual(SpokenList.format(flowers), "1. ซื้อดอกไม้สองดอก\n2. ส่งพัสดุ")
    }

    func testRejectCompoundWordsAndUnsupportedOrdinals() {
        for input in [
            "ข้อสอบวันนี้ข้อแรกง่ายมากข้อสองพอไหวสวนข้อสุดท้ายยากจนต้องเดา",
            "คะแนนข้อหนึ่งได้เต็มข้อสองได้ครึ่งเดียวข้อสามไม่ได้เลย",
            "จุดแรกที่แวะคือปั๊มน้ำมันจุดต่อไปคือร้านกาแฟริมทาง",
            "จุดนัดพบอยู่หลังจุดจอดรถและจุดรับส่งผู้โดยสาร",
            "จุดไฟแล้ววางจุดเทียนไว้ตรงจุดกลางโต๊ะ", "จุดแข็งของเขาคือรู้จุดอ่อนและจุดเด่นตัวเอง",
            "เมื่อกี้ขีดผิดช่องเลยต้องขีดใหม่", "นัดแรกเสมอนัดที่สองชนะนัดที่สามแพ้",
            "มีสี่ข้อข้อแรกโทรหาแม่ข้อสองซื้อไข่ข้อสามปิดไฟ",
            "สรุปมี 4 ข้อดังนี้ ข้อแรกโทรหาแม่ ข้อสองซื้อไข่ ข้อสามปิดไฟ",
            "ข้อแรกเลี้ยวขวาที่แยกถัดไปแล้วจอดรถ", "เปิดแดชบอร์ดดูยอดขายแล้วแชร์แดชบอร์ดให้ทีมดูด้วย",
            "หมูขีดละสามสิบบาทกุ้งขีดละห้าสิบบาท", "ไม้ขีดไฟกับไม้ขีดกล่องนี้",
            "ขีดเขียนกำแพงแล้วขีดข่วนโต๊ะ", "ข้อแรกเปิดไฟข้อสองปิดประตูข้อสามสิบตรวจงาน",
            (1...12).map { "ข้อ \($0) ซื้อของ" }.joined(separator: " ")
        ] {
            XCTAssertEqual(SpokenList.format(input), input)
        }
    }

    func testBareNumbersBesideQuantities() {
        let ambiguous = "ข้อแรกเปิดไฟข้อสองอ่านหนังสือสามอ่านสามส่งรายงาน"
        XCTAssertEqual(SpokenList.format(ambiguous), ambiguous)
        XCTAssertEqual(SpokenList.format("ข้อแรกเตรียมสายไฟข้อสองซื้อปลั๊กพ่วงสามตาสามเก็บอุปกรณ์"),
                       "1. เตรียมสายไฟ\n2. ซื้อปลั๊กพ่วงสามตา\n3. เก็บอุปกรณ์")
        XCTAssertEqual(SpokenList.format("อย่างแรกวอร์มร่างกายสองสควอตสามเซตสามแพลงก์หนึ่งนาทีสี่ยืดกล้ามเนื้อ"),
                       "1. วอร์มร่างกาย\n2. สควอตสามเซต\n3. แพลงก์หนึ่งนาที\n4. ยืดกล้ามเนื้อ")
        XCTAssertEqual(SpokenList.format("ข้อแรกซื้อเสื้อสองตัวสีขาวข้อสุดท้ายส่งของ"),
                       "1. ซื้อเสื้อสองตัวสีขาว\n2. ส่งของ")
        XCTAssertEqual(SpokenList.format("ข้อแรกเตรียมของสองถุงนอนสามเต็นท์ข้อสุดท้ายไฟฉาย"),
                       "1. เตรียมของ\n2. ถุงนอน\n3. เต็นท์\n4. ไฟฉาย")
        XCTAssertEqual(SpokenList.format("ข้อแรกเดินเร็วข้อสองวิ่งสามรอบสามยืดกล้ามเนื้อ"),
                       "1. เดินเร็ว\n2. วิ่งสามรอบ\n3. ยืดกล้ามเนื้อ")
    }

    func testShortThingsBetweenSpokenOrdinals() {
        let cases = [
            ("ข้อแรกกาแฟสองนมข้อสุดท้ายน้ำ", "1. กาแฟ\n2. นม\n3. น้ำ"),
            ("ข้อแรกนมสองไข่ข้อสามข้าว", "1. นม\n2. ไข่\n3. ข้าว"),
            ("ข้อ 1 นม 2 ไข่ ข้อ 3 ข้าว", "1. นม\n2. ไข่\n3. ข้าว"),
            ("ข้อแรกนมสองไข่สามข้าวข้อสุดท้ายน้ำ", "1. นม\n2. ไข่\n3. ข้าว\n4. น้ำ"),
            ("ข้อหนึ่งหมูข้อสองไก่สามปลาข้อสุดท้ายกุ้ง", "1. หมู\n2. ไก่\n3. ปลา\n4. กุ้ง"),
            ("ซื้อของดังนี้ข้อแรกสบู่สองแชมพูข้อสุดท้ายน้ำขอบคุณครับ", "ซื้อของดังนี้\n1. สบู่\n2. แชมพู\n3. น้ำ\nขอบคุณครับ")
        ]
        for (input, output) in cases {
            XCTAssertEqual(SpokenList.format(input), output, input)
        }
    }

    func testShortQuantitiesAnswersAndReferencesStay() {
        for input in [
            "ข้อแรกผ่านแล้วสองก็ผ่านสามยังไม่ตรวจเลย", "ข้อแรกผ่านแล้วสองไม่ผ่านสามยังไม่ตรวจเลย",
            "ข้อแรกผ่านสองก็ผ่านข้อสามยังไม่ตรวจ", "ข้อแรกง่ายสองยากข้อสามง่าย", "ข้อแรกเอสองบีข้อสามซี",
            "ข้อแรกชาเย็นสองหวานน้อยข้อสุดท้ายน้ำ", "ข้อแรกกาแฟสองช็อตข้อสุดท้ายนม", "ข้อแรกนมสองกล่องข้อสามข้าว", "ข้อแรกนุมสองกล้องข้อสามข่าเรา", "ข้อแรกเทียนสองแท่งข้อสุดท้ายไม้ขีด",
            "ข้อแรกกาแฟสองนมหนึ่งข้อสุดท้ายน้ำ", "ข้อแรกนมสองนมข้อสุดท้ายน้ำ", "ข้อแรกหมูสองหมู่ข้อสุดท้ายไก่",
            "ข้อแรกนมสองไข่", "ข้อแรกนมสองไข่ข้อสี่ข้าว", "อ่านข้อแรกนมสองไข่ข้อสามข้าว", "เฉลยข้อแรกนมสองไข่ข้อสามข้าว"
        ] {
            XCTAssertEqual(SpokenList.format(input), input)
        }
    }

    func testFormattingPreservesRecognizerMetadata() {
        var result = Transcription(text: "ข้อแรกเปิดแอปข้อสุดท้ายกดบันทึก", tokens: [4, 2], audioSeconds: 5,
                                   featureSeconds: 0.1, encoderSeconds: 0.3, decoderSeconds: 0.2, keywords: ["แอป"])
        result.formatSpokenLists()
        XCTAssertEqual(result.text, "1. เปิดแอป\n2. กดบันทึก")
        XCTAssertEqual(result.tokens, [4, 2])
        XCTAssertEqual(result.keywords, ["แอป"])
        XCTAssertEqual(result.audioSeconds, 5)
        XCTAssertEqual(result.totalSeconds, 0.6, accuracy: 1e-6)
    }
}
