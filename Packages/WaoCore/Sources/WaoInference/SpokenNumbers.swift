import Foundation
import NaturalLanguage

enum SpokenNumbers {
    private static let digits = [
        "ศูนย์": 0, "หนึ่ง": 1, "สอง": 2, "สาม": 3, "สี่": 4, "ห้า": 5,
        "หก": 6, "เจ็ด": 7, "แปด": 8, "เก้า": 9,
    ]
    private static let places = [
        "สิบ": 10, "ร้อย": 100, "พัน": 1_000, "หมื่น": 10_000, "แสน": 100_000, "ล้าน": 1_000_000,
    ]
    private static let token = try! NSRegularExpression(
        pattern: (Array(digits.keys) + Array(places.keys) + ["เอ็ด", "ยี่", "จุด", "[๐-๙]+"]).sorted().joined(separator: "|"))
    private static let units = Set("""
        บาท สตางค์ ดอลลาร์ ยูโร เปอร์เซ็นต์ กิโล กิโลเมตร กิโลกรัม กรัม มิลลิกรัม ตัน ลิตร มิลลิลิตร เมตร เซนติเมตร มิลลิเมตร
        วินาที นาที ชั่วโมง โมง ทุ่ม นาฬิกา วัน สัปดาห์ เดือน ปี คืน อาทิตย์ ขวบ คน ท่าน ราย ตัว เล่ม ชุด คู่ ชิ้น ใบ
        แผ่น แผง ฟอง ห่อ กล่อง ถุง ขวด กระป๋อง จาน แก้ว ถ้วย ช้อน ดอก ลูก ก้อน เครื่อง คัน หลัง ห้อง ห้องนอน ห้องน้ำ ครั้ง รอบ
        ข้อ อย่าง เรื่อง รายการ ไฟล์ ฉบับ โครงการ แห่ง ดาว คะแนน หน้า แพ็ก อัน ตำแหน่ง โมงเช้า โมงเย็น บาทถ้วน
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let identifiers = ["เบอร์", "เบอร์โทร", "เบอร์โทรศัพท์", "หมายเลข", "รหัส", "เลขบัญชี", "เลขที่"]
    private static let leads = ["ราคา", "จำนวน", "ทั้งหมด", "รวมเป็น", "วันที่", "ปีพ.ศ.", "ชั้น", "ห้อง", "อายุ", "เวลา", "ยอด", "จ่าย", "ประมาณ", "บ่าย"]

    static func format(_ text: String) -> String {
        let matches = token.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return text }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.setLanguage(.thai)
        tokenizer.string = text
        func boundary(_ i: String.Index) -> Bool {
            i == text.endIndex || i == text.startIndex || text[i].isWhitespace || tokenizer.tokenRange(at: i).lowerBound == i
        }
        var output = ""
        var copied = text.startIndex
        var start = copied
        var end = copied
        var words: [String] = []

        func flush() {
            guard !words.isEmpty else { return }
            defer { words.removeAll(keepingCapacity: true) }
            let before = text[..<start].suffix(24).trimmingCharacters(in: .whitespaces)
            let after = text[end...].drop(while: { $0 == " " })
            let standalone = before.isEmpty && after.isEmpty
            let identifier = identifiers.contains(where: before.hasSuffix)
            let numeric = words.count == 1 && words[0].first?.isNumber == true
            guard let value = read(words, identifier: identifier) else { return }
            if !numeric && !standalone {
                if before.hasSuffix("ข้อ") || before.hasSuffix("ข้อที่") { return }
                if after.hasPrefix("ครั้งที่") || after.hasPrefix("อันไหน") { return }
                let year = before.hasSuffix("ปี") && value.count == 4 && Int(value) != nil
                let measured = units.contains { unit in
                    guard after.hasPrefix(unit) else { return false }
                    return boundary(after.prefix(unit.count).endIndex)
                }
                let earlyHour = before.hasSuffix("ตี") && ["1", "2", "3", "4", "5"].contains(value)
                guard earlyHour || words.count > 1 || boundary(start) else { return }
                guard measured || (boundary(end) && (year || earlyHour || identifier || leads.contains(where: before.hasSuffix))) else {
                    return
                }
                if words == ["หนึ่ง"] && after.hasPrefix("ใน") { return }
            }
            output += text[copied..<start]
            if start > text.startIndex, thai(text[text.index(before: start)]) { output += " " }
            output += value
            if end < text.endIndex, thai(text[end]) { output += " " }
            copied = end
        }

        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            let gap = text[end..<range.lowerBound]
            let connector = gap.trimmingCharacters(in: .whitespaces)
            if connector == "ใน" || connector == "ส่วน" {
                if read(words, identifier: false) != nil, digits[String(text[range])] != nil {
                    words.append(connector)
                } else {
                    flush()
                }
            } else if !connector.isEmpty {
                flush()
            }
            if words.isEmpty { start = range.lowerBound }
            end = range.upperBound
            words.append(String(text[range]))
        }
        flush()
        output += text[copied...]
        return output
    }

    private static func thai(_ c: Character) -> Bool {
        guard let first = c.unicodeScalars.first else { return false }
        return (0x0E01...0x0E4E).contains(first.value)
    }

    private static func series(_ words: ArraySlice<String>) -> String? {
        guard !words.isEmpty else { return nil }
        let values = words.compactMap { digits[$0] }
        return values.count == words.count ? values.map(String.init).joined() : nil
    }

    private static func read(_ words: [String], identifier: Bool) -> String? {
        if words.count == 1, words[0].first?.isNumber == true {
            return words[0].compactMap(\.wholeNumberValue).map(String.init).joined()
        }
        if identifier, let code = series(words[...]) { return code }
        if words == ["ร้อย", "เอ็ด"] { return nil }
        let point = words.firstIndex(of: "จุด") ?? words.count
        let whole = words[..<point]
        let value: Int
        if let million = whole.firstIndex(of: "ล้าน") {
            guard let high = integer(whole[..<million]), high > 0 else { return nil }
            let rest = whole[(million + 1)...]
            guard let low = rest.isEmpty ? 0 : integer(rest) else { return nil }
            value = high * 1_000_000 + low
        } else {
            guard let number = integer(whole) else { return nil }
            value = number
        }
        if point == words.count { return String(value) }
        guard let fraction = series(words[(point + 1)...]) else { return nil }
        return "\(value).\(fraction)"
    }

    private static func integer(_ words: ArraySlice<String>) -> Int? {
        guard !words.isEmpty else { return nil }
        if words.count == 1, let word = words.first, let digit = digits[word] { return digit }
        var sum = 0
        var previous = 1_000_000
        var pending: Int?
        for i in words.indices {
            let word = words[i]
            if let digit = digits[word], digit > 0, pending == nil {
                pending = digit
            } else if word == "ยี่", pending == nil, i + 1 < words.endIndex, words[i + 1] == "สิบ" {
                pending = 2
            } else if word == "เอ็ด", i == words.endIndex - 1, sum > 0, pending == nil {
                return sum + 1
            } else if let place = places[word], place < previous {
                guard pending != nil || place == 10 || (i == words.startIndex && place == 100) else { return nil }
                sum += (pending ?? 1) * place
                previous = place
                pending = nil
            } else {
                return nil
            }
        }
        return sum + (pending ?? 0)
    }
}
