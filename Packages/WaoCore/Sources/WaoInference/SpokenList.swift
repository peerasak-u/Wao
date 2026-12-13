import Foundation

enum SpokenList {
    struct Proposal: Encodable {
        let text: String
        let features: [Double]
    }

    static func format(_ text: String) -> String {
        guard let proposal = propose(text) else { return text }
        let weights = SpokenListModel.coefficients
        guard weights.count == proposal.features.count else { return text }
        let score = zip(weights, proposal.features).reduce(SpokenListModel.intercept) { $0 + $1.0 * $1.1 }
        return score >= 0 ? proposal.text : text
    }

    private enum Ordinal: Equatable {
        case number(Int), next, last, bullet
    }

    private struct Marker {
        let range: Range<String.Index>
        let ordinal: Ordinal
        let bare: Bool
        var homophone = false
    }

    private static let numbers = ["หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า", "สิบ"]
    private static let numberPattern = numbers.joined(separator: "|") + "|[0-9๐-๙]+"
    private static let marker = try! NSRegularExpression(pattern:
        #"(?:หัวข้อ|ข้อ|ประการ|อย่าง|(?<!ก้าว)ย่าง(?=แรก|สุดท้าย)|ขั้นตอน|ขั้น|เรื่อง|ประเด็น|รายการ|อันดับ|ลำดับ|อัน|เหตุผล|สาเหตุ|คิว(?=แรก|"#
        + #"ที่)|เฟ[สศ](?=แรก|ที่)|จุด|คำถาม|วิธี|"#
        + #"สเต็ป|มติ|เป้าหมาย|ตัว(?=ที่|แรก)|เบอร์(?=หนึ่ง|สอง|สาม|สี่))\s*(?:ที่\s*)?("#
        + numberPattern + #"|แรกสุด|แรก|หนึง|นึง|นึ่ง|สุดท้าย|ถัดมา|ต่อมา|ต่อไป|ถัดไป)"#
        + #"|(อีกข้อ|ถัดมา|ถัดไป|ต่อมา|สุดท้าย|แรกสุด)"#
        + #"|((?:ขีดกลาง|ขีด(?!จำกัด|ความสามารถ|เส้น|ฆ่า|แบต|ละ|เขียน|ข่วน|ผิด|ถูก|ใหม่|ออก|ทับ|ใต้|บน|ลง|ช่อง|ทิ้ง)|หัวข้อย่อย|"#
        + #"บ[ุู](?:[ลนญร]?เล็(?:[ตดท]|(?=[เแโใไ]))|ลเล[ตท])|(?<!รัฐ|พยา|อภิ|เทศ)บ(?:[ัะา]?[ลร]|รร)ลิ(?![่้๊๋]|สติก)|"#
        + #"ดอกจันทร์(?!กะพ้อ)|ดอกจัน(?!ทร์)|เครื่องหมายลบ|แด[ชสซ](?!บอ[รดท]|แคม|ก์)|dash(?![A-Za-z])|"#
        + #"bullet(?![A-Za-z]))(?:แรก|ต่อไป|ถัดไป|สุดท้าย)?)"#
        + "|(" + numberPattern + "|นึ่ง|หนึง|นึง|ส่อง|ส้อง)", options: [.caseInsensitive])
    private static let unit = try! NSRegularExpression(pattern:
        #"^(?:สิบ|ร้อย|พัน|หมื่น|แสน|ล้าน|บาท|สตางค์|เปอร์เซ็นต์|โมง|ทุ่ม|นาฬิกา|เดือน|นาที|ชั่วโมง|วินาที|วัน|คืน|"#
        + #"ปี|สัปดาห์|อาทิตย์|ครั้ง|รอบ|คะแนน|จุด|ฟอง|แผง|ขวด|คน|ใบ|เล่ม|แผ่น|แก้ว|กล่อง|ถุง|ชุด|ชิ้?น|จาน|ชาม|"#
        + #"โหล|ลัง|ห่อ|กระป๋อง|กรัม|กิโลกรัม|ท่าน|ฝ่าย|ส่วน|เท่า|ดวง|เม็ด|แถว|คัน|ก้อน|ห้อง|กลุ่ม|คิว|มื้อ|คำ|"#
        + #"บรรทัด|หน้า|อัน|ตัว|เครื่อง|กิโล|โล(?!ด)|เมตร|ลิตร|คู่|แพ็ก|แพ็ค|ไฟล์|ลูก|โครงการ|มิติ|แยก|ดอก|หวี|"#
        + #"เซ็?ต|พี่น้อง|แพลตฟอร์ม|สี(?!่)|ภาษา|งวด|ช้อน|ซอง|นิ้ว|หลัง(?!จาก|เลิก|อาหาร)|ต้น(?!ทุน|ฉบับ|แบบ)|เส้น(?!ทาง|ผม)|ตา(?!ราง|ก|ม|ย)|"#
        + #"สาขา|ราย|ครับ|ค่ะ|แห่ง|รายการ|ข้อ|ที่นั่ง|%|[.,:/-]\d)"#)
    private static let valuePrefix = try! NSRegularExpression(pattern:
        #"(?:ที่|ลำดับ|หมายเลข|เบอร์|เวลา|บ่าย|ตี|ทุ่ม|เที่ยง|อีก|ถึง|ละ|ชั้น|ห้อง|ซอย|สิบ|(?<!เรียบ)ร้อย|พัน|"#
        + #"หมื่น|แสน|ล้าน|จุด|วันที่|จำนวน|บท|เวอร์ชัน|รุ่น|จาก|\d[.,:/-])$"#)

    private static let compound = try! NSRegularExpression(pattern:
        #"^(?:คู่แข่ง|ตัวหนังสือ|ตัวอย่าง|ตัวเลข|ใบรับรอง|ใบสมัคร|ใบเสร็จ|ใบกำกับ|ใบอนุญาต|ใบขับขี่|ฝ่ายบุคคล|"#
        + #"เครื่องมือ|เครื่องเขียน|เครื่องดื่ม|รายการที่|รายงาน|รายชื่อ|รายได้|รายจ่าย|ลูกค้า|ลูกน้อง|ลูกชิ้?น|"#
        + #"ถุงเท้า|ถุงมือ|ถุงนอน|หน้ากาก|คำถาม|คำตอบ|ส่วนลด|วัน(?:จันทร์|อังคาร|พุธ|พฤหัส|ศุกร|เสาร์|อาทิตย์|หยุด))"#)
    private static let approximate = try! NSRegularExpression(pattern:
        #"^(?:สอง|สาม(?!ี|ารถ)|สี่|ห้า(?!ม|ง)|หก|เจ็ด|แปด|เก้า(?!อี้)|[0-9๐-๙])"#)
    private static let quantityTail = try! NSRegularExpression(pattern:
        #"^(?:ต่อ|ให้|ใน|ที่|ละ|และ|กับ|แล้ว|ครับ|ค่ะ|นะ|จาก|ก่อน|หลัง|ตอน|วัน|ของ|นี้|นั้น|ถึง|พร้อม|มา|ไป|เท่า|ต้อง|เป็น)"#)
    private static let completeQuantity = try! NSRegularExpression(pattern:
        "(?:" + numberPattern + #"|สิบ|ร้อย|พัน|หมื่น|แสน|ล้าน)(?:บาท|เปอร์เซ็นต์|นาที|ชั่วโมง|เมตร|กิโล|วัน|เดือน|ปี|ครั้ง|รอบ|คน|ตัว|ชิ้น|อัน)$"#)
    private static let period = ["หน้า", "วัน", "ครั้ง", "รอบ", "คน", "เดือน", "ปี", "บรรทัด", "สัปดาห์", "อาทิตย์", "งวด"]

    private static let shortNouns: Set<String> = [
        "กาแฟ", "ชา", "ชาเย็น", "โกโก้", "นม", "นมสด", "น้ำ", "ไข่", "ไข่ไก่", "ข้าว", "หมู", "ไก่", "ปลา", "กุ้ง", "ปู",
        "เนื้อ", "ผัก", "ผลไม้", "กล้วย", "ส้ม", "มะนาว", "พริก", "เกลือ", "เนย", "แป้ง", "ชีส", "สบู่", "แชมพู",
        "เสื้อ", "กางเกง", "หมวก", "ถุงเท้า", "หมอน", "ผ้าห่ม", "ปากกา", "ดินสอ", "สมุด", "กาว", "กระดาษ"
    ]

    private static func number(_ word: String) -> Int? {
        if let i = numbers.firstIndex(of: word) { return i + 1 }
        if ["แรก", "แรกสุด", "นึง", "หนึง", "นึ่ง"].contains(word) { return 1 }
        if ["ส่อง", "ส้อง"].contains(word) { return 2 }
        if word.count == 1 { return word.first?.wholeNumberValue }
        return word == "10" || word == "๑๐" ? 10 : nil
    }

    private static func markers(_ text: String) -> [Marker] {
        let matches = marker.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count <= 80 else { return [] }
        var result: [Marker] = []
        for m in matches {
            guard let range = Range(m.range, in: text),
                  range.lowerBound.samePosition(in: text) != nil,
                  range.upperBound.samePosition(in: text) != nil else { continue }
            let bare = m.range(at: 4).location != NSNotFound
            let ordinal: Ordinal
            if m.range(at: 3).location != NSNotFound {
                ordinal = .bullet
            } else {
                let word = String(text[Range(m.range(at: 1), in: text) ?? range])
                if let n = number(word) {
                    ordinal = .number(n)
                } else if word == "สุดท้าย" {
                    ordinal = .last
                } else if ["อีกข้อ", "ต่อไป", "ถัดไป", "ต่อมา", "ถัดมา"].contains(word) {
                    ordinal = .next
                } else {
                    if !bare { return [] }
                    continue
                }
            }
            let token = text[range]
            let prefix = text[..<range.lowerBound].suffix(12).trimmingCharacters(in: .whitespaces)
            let following = text[range.upperBound...].prefix(18).trimmingCharacters(in: .whitespaces)
            if token.hasPrefix("เบอร์"), result.contains(where: { $0.ordinal == .bullet }) { continue }
            if !bare, case .number = ordinal, following.hasPrefix("สิบ") || following.hasPrefix("ร้อย") { return [] }
            if ["สุดท้าย", "ถัดไป"].contains(token), period.contains(where: prefix.hasSuffix) { continue }
            if m.range(at: 2).location != NSNotFound, token != "อีกข้อ", token != "แรกสุด",
               !command.matches(following) || following.hasPrefix("ให้") { return [] }
            let counted = token.hasPrefix("อย่าง") || (["ข้อ", "เรื่อง", "รายการ", "ประเด็น", "ขั้นตอน", "อัน"].contains(where: token.hasPrefix) && result.allSatisfy(\.bare))
            if counted, case .number = ordinal,
               prefix.last?.isNumber == true || numbers.contains(where: prefix.hasSuffix),
               let numeral = Range(m.range(at: 1), in: text),
               !["แรก", "แรกสุด"].contains(String(text[numeral])) {
                result.append(Marker(range: numeral, ordinal: ordinal, bare: true))
                continue
            }
            if token.hasPrefix("เบอร์") && !text.hasPrefix("เบอร์หนึ่ง") { continue }
            if token.hasPrefix("ข้อ"),
               ["ใน", "ตาม", "อ้างถึง", "เหมือน", "กติกา"].contains(where: prefix.hasSuffix) { continue }
            result.append(Marker(range: range, ordinal: ordinal, bare: bare, homophone: ["ส่อง", "ส้อง"].contains(String(token))))
        }
        return result
    }

    private static func usableNumber(_ m: Marker, in text: String) -> Bool {
        let left = String(text[..<m.range.lowerBound].suffix(16)).trimmingCharacters(in: .whitespaces)
        let right = String(text[m.range.upperBound...].prefix(16)).trimmingCharacters(in: .whitespaces)
        if text[m.range] == "สาม", ["ารถ", "เหลี่ยม", "ย่าน"].contains(where: right.hasPrefix) { return false }
        if m.homophone || unit.matches(right) && !compound.matches(right) { return false }
        if approximate.matches(right) { return false }
        if left.hasSuffix("ห้อง") || left.hasSuffix("หน้า") { return command.matches(right) }
        if left.hasSuffix("ทุ่ม"), command.matches(right) { return true }
        return !valuePrefix.matches(left)
    }

    private static func trimmed(_ text: String, _ start: String.Index, _ stop: String.Index) -> String {
        text[start..<stop].trimmingCharacters(in: .whitespaces)
    }

    private static func possibleNumber(_ m: Marker, in text: String, before stop: String.Index) -> Bool {
        let left = String(text[..<m.range.lowerBound].suffix(16)).trimmingCharacters(in: .whitespaces)
        let body = trimmed(text, m.range.upperBound, stop)
        if m.homophone { return body.count >= 5 && !left.hasSuffix("กล้อง") }
        guard completeQuantity.matches(left),
              let match = unit.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
              let end = Range(match.range, in: body)?.upperBound else { return false }
        let rest = body[end...].trimmingCharacters(in: .whitespaces)
        return rest.count >= 4 && !quantityTail.matches(rest)
    }

    private static func gap(after item: Marker, position: Int, next: Marker?, in text: String,
                            candidates: [Marker]) -> [Marker]? {
        let stop = next?.range.lowerBound ?? text.endIndex
        let limit: Int?
        if let next, case .number(let n) = next.ordinal { limit = n } else { limit = nil }
        let local = candidates.filter { $0.range.lowerBound >= item.range.upperBound && $0.range.upperBound <= stop }
        var result: [Marker] = []
        var expected: Int { position + result.count + 1 }
        for (i, candidate) in local.enumerated() {
            let start = (result.last ?? item).range.upperBound
            if let last = result.last, last.ordinal == candidate.ordinal, usableNumber(candidate, in: text) {
                let between = trimmed(text, last.range.upperBound, candidate.range.lowerBound)
                if between.count <= 4 {
                    if command.matches(between) || between.isEmpty { return nil }
                    result[result.count - 1] = candidate
                }
                continue
            }
            if let limit, limit <= expected { break }
            guard candidate.ordinal == .number(expected) else { continue }
            let prefix = trimmed(text, start, candidate.range.lowerBound)
            let suffix = trimmed(text, candidate.range.upperBound, stop)
            guard !prefix.isEmpty, !suffix.isEmpty else { continue }
            if limit == nil, prefix.hasSuffix("ชัน") || prefix.hasSuffix("ชั้น")
                || (suffix.hasPrefix("ดาว") && !suffix.hasPrefix("ดาวน์โหลด")) { return nil }
            if usableNumber(candidate, in: text) {
                result.append(candidate)
                continue
            }
            let later = local[(i + 1)...]
            if later.contains(where: { $0.ordinal == candidate.ordinal && usableNumber($0, in: text) }) { continue }
            let following = later.first { $0.ordinal == .number(expected + 1) && usableNumber($0, in: text) }
            if following != nil || limit == expected + 1,
               possibleNumber(candidate, in: text, before: following?.range.lowerBound ?? stop) {
                result.append(candidate)
            } else if limit == nil, next != nil, following != nil || possibleNumber(candidate, in: text, before: stop) {
                return nil
            }
        }
        if limit == nil, result.count == 1, let single = result.first {
            let body = trimmed(text, single.range.upperBound, stop)
            let previous = trimmed(text, item.range.upperBound, single.range.lowerBound)
            let supported = position >= 2 || next != nil
            let short = next != nil && shortNouns.contains(previous) && shortNouns.contains(body)
            if !command.matches(body) && !short && !(supported && previous.count >= 5 && body.count >= 5) { return [] }
        }
        return result
    }

    private static func bareSeries(_ candidates: [Marker], in text: String) -> [Marker] {
        var series: [Marker] = []
        for m in candidates where m.bare && m.ordinal == .number(series.count + 1) && usableNumber(m, in: text) {
            series.append(m)
        }
        return series
    }

    private static let bulletPoint = try! NSRegularExpression(pattern:
        #"^\s*(?:พอยต์|พอยท์|พอยน์|พอย|พ้น|point(?![A-Za-z]))(?:แรก|ต่อไป|ถัดไป|สุดท้าย)?"#, options: [.caseInsensitive])
    private static let closedCue = try! NSRegularExpression(pattern: "^ก(?:[เแโใไ]|[ขคงจชซดทนปผฝพฟมยหฮ][ะ-ฺ็-์])")
    private static let shortCue = try! NSRegularExpression(pattern: "บลิก(?!ไนต์)")

    private static func completeBullets(_ cues: [Marker], in text: String) -> [Marker] {
        let kinds = Set(cues.map { cue -> Unicode.Scalar? in
            switch text[cue.range].lowercased().unicodeScalars.first {
            case "b": return "บ"
            case "d": return "แ"
            case let first: return first
            }
        })
        guard kinds.count == 1 else { return [] }
        guard kinds == ["บ"] else { return cues }
        let rests = cues.map { String(text[$0.range.upperBound...].prefix(24)) }
        let points = rests.map { rest in
            bulletPoint.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest))
                .flatMap { Range($0.range, in: rest) }.map { rest[$0].unicodeScalars.count }
        }
        let closed = cues.allSatisfy { text[$0.range].hasSuffix("ลิ") } && rests.allSatisfy { $0.hasPrefix("ก") }
            && rests.contains(where: closedCue.matches)
        guard closed || points.allSatisfy({ $0 != nil }) else { return cues }
        var result = zip(cues, points).map { cue, point in
            let end = text.unicodeScalars.index(cue.range.upperBound, offsetBy: closed ? 1 : point ?? 0)
            return Marker(range: cue.range.lowerBound..<end, ordinal: .bullet, bare: false)
        }
        if closed {
            result += shortCue.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                Range(match.range, in: text).map { Marker(range: $0, ordinal: .bullet, bare: false) }
            }
            result.sort { $0.range.lowerBound < $1.range.lowerBound }
            for (a, b) in zip(result, result.dropFirst()) where a.range.upperBound >= b.range.lowerBound {
                return []
            }
        }
        return result
    }

    private static let hesitation = try! NSRegularExpression(pattern: #"^(?:(?:เอ่อ|เอ้อ|อ่า|อืม)\s*)*$"#)
    private static let correction = try! NSRegularExpression(pattern:
        #"^(?:(?:เอ่อ|เอ้อ|อ่า|อืม|เอ้ย|เอ๊ย|เอย|ไม่ใช่สิ|ขอโทษ|โทษที)\s*)+$"#)

    private static func regularAnchors(_ explicit: [Marker], in text: String) -> [Marker]? {
        func isAnchor(_ m: Marker) -> Bool { text[m.range].hasPrefix("ข้อ") }
        guard let first = explicit.first, isAnchor(first) else { return nil }
        var anchors: [Marker] = []
        var stray: (marker: Marker, after: Int)?
        for m in explicit {
            guard isAnchor(m) else {
                guard stray == nil else { return nil }
                stray = (m, anchors.count)
                continue
            }
            if let last = anchors.last {
                let between = trimmed(text, last.range.upperBound, m.range.lowerBound)
                if correction.matches(between) && !hesitation.matches(between)
                    || last.ordinal == m.ordinal && hesitation.matches(between) {
                    anchors[anchors.count - 1] = Marker(range: last.range.lowerBound..<m.range.upperBound,
                                                        ordinal: m.ordinal, bare: false)
                    continue
                }
            }
            anchors.append(m)
        }
        guard anchors.count >= 3, anchors.count < explicit.count else { return nil }
        for (i, anchor) in anchors.enumerated() where anchor.ordinal != .number(i + 1) {
            guard anchor.ordinal == .last, i == anchors.count - 1 else { return nil }
        }
        if let (marker, position) = stray {
            guard case .number(let n) = marker.ordinal else { return nil }
            let numberedNext = position < anchors.count && anchors[position].ordinal != .last
            let mention = numberedNext && (n > position + 1 || text[marker.range].hasPrefix("ตัว"))
            guard n <= position || mention else { return nil }
        }
        return anchors
    }

    private static func sequence(_ text: String) -> [Marker] {
        let found = markers(text)
        var explicit = found.filter { !$0.bare }
        let bullets = explicit.filter { $0.ordinal == .bullet }
        if bullets.count >= 2 {
            let cues = completeBullets(bullets, in: text)
            let mention = cues.count >= 3 && explicit.count == bullets.count + 1 && explicit.first?.ordinal == .bullet
            return bullets.count == explicit.count || mention ? cues : []
        }
        guard let opening = explicit.first else {
            let series = bareSeries(found, in: text)
            return series.count >= 3 ? series : []
        }
        if let anchors = regularAnchors(explicit, in: text) { explicit = anchors }
        let bare = found.filter(\.bare)
        let earlier = bare.filter { $0.range.upperBound < opening.range.lowerBound }
        if opening.ordinal == .number(2), explicit.count >= 2,
           let first = earlier.last(where: { $0.ordinal == .number(1) && usableNumber($0, in: text) }) {
            explicit.insert(first, at: 0)
        } else if opening.ordinal != .number(1), opening.ordinal != .bullet {
            let series = bareSeries(earlier, in: text)
            if series.count >= 2, opening.ordinal == .last || opening.ordinal == .number(series.count + 1) {
                explicit = series + explicit
            }
        }
        guard explicit.first?.ordinal == .number(1) else { return [] }
        var chosen: [Marker] = []
        for (i, item) in explicit.enumerated() {
            guard item.ordinal != .bullet else { return [] }
            if case .number(let n) = item.ordinal, n != chosen.count + 1 { return [] }
            chosen.append(item)
            if item.ordinal == .last { return i == explicit.count - 1 ? chosen : [] }
            let next = i + 1 < explicit.count ? explicit[i + 1] : nil
            guard let filled = gap(after: item, position: chosen.count, next: next, in: text, candidates: bare) else {
                return []
            }
            chosen += filled
        }
        return chosen
    }

    private static let reference = try! NSRegularExpression(pattern:
        #"(?:ข้อสอบ|เฉลย|โจทย์|มาตรา|ให้คะแนน|ระหว่างข้อ|ข้อกำหนด|เปรียบเทียบ|เทียบกับ|ได้กี่คะแนน|ต่างกัน|"#
        + #"ทำไม่ทัน|หรือเปล่า|หมายถึงข้อ|ตามข้อ|ผิดข้อ|อ้างถึง|ข้ามข้อ|ดีกว่า|ง่ายกว่า|ยากกว่า|เหมือนกัน|เขียนว่า|"#
        + #"สัญญาข้อ|ข้อบังคับ|วรรค|คำตอบ|คำถามข้อ)"#)
    private static let afterMarker = try! NSRegularExpression(pattern:
        #"^(?:กับ|และ|หรือ|ถึงข้อ|ของคุณ|ของสัญญา|ในสัญญา|ที่คุณ|ที่ลอง|ที่ให้|ก็ยัง|ต่างกัน|เหมือนกัน|ใช่ไหม|"#
        + #"ไม่ใช่|ง่ายกว่า|ยากกว่า|เนี่ย|นั้น|นี่|ตอบว่า|ตอบถูก|ตอบผิด)"#)
    private static let beforeMarker = try! NSRegularExpression(pattern:
        #"(?:เทียบ|แต่|ส่วน|กับ|หรือ|ถึง|ใน|ของ|กว่า|ตาม|ข้าม|ตอบ|เลือก|ยกเว้น|พอถึง)$"#)
    private static let command = try! NSRegularExpression(pattern:
        #"^(?:เราจะ|ให้|ต้อง|ห้าม|อย่า|ช่วย|เปิด|ปิด|กด|เช็ก|เช็ค|ตรวจ|แก้|ส่ง|ทำ|กรอก|เลือก|ตั้ง|จัด|ซื้อ|จ่าย|"#
        + #"เก็บ|เตรียม|นัด|โทร|จอง|รับ|ไป|กลับ|อ่าน|เขียน|กิน|ล้าง|เปลี่ยน|วาง|ลอง|เพิ่ม|ลด|ลบ|ย้าย|นำ|เอา|ดื่ม|"#
        + #"เดิน|วิ่ง|เติม|อัป|อัพ|ตัด|ปอก|ใส่|รอ|กวาด|ถู|จด|ทดสอบ|หายใจ|แปรง|พิมพ์|ชำระ|อาบ|ออก|พัก|ซัก|หั่น|"#
        + #"บันทึก|ชาร์จ|แนบ|แจ้ง|คุย|ติดต่อ|ป้อน|นอน|ปลุก|โอน|ชง|แลก|ยืด|ต่อ|ลง|ยืม|หัน|ท่อง|งด|จ้าง|ดับ|ยก|ขาย|"#
        + #"ถ่าย|นับ|ยืนยัน|สร้าง|หา|ต้ม|ปั่น|สแกน|ปรับ|สมัคร|สั่ง|ฝึก|แบ่ง|สรุป|ชวน|ตาก|พูด|ฟัง|อธิบาย|ขยาย|"#
        + #"แต่งตั้ง|เช็ด|สระ|ขึ้น|เลื่อน|กรุณา|ป้องกัน|เปรียบเทียบ|ติด|เชื่อม|ค้นหา|มัดจำ|ร้อง|บอก|เคลียร์|แวะ|รีด|ดู|"#
        + #"ขน|แช่|ตอก|ตี|เจียว|ผสม|คืน|สำรวจ|สรุปผล|เข้าร่วม|เช่า|ฝึกซ้อม|แปลง|ใช้|รักษา|ยื่น|สวม|จับ|วัด|สอน|ขอ|กู้|ประชุม|ปรุง|จบ|สำรอง|คัดลอก|ดาวน์โหลด|สื่อสาร|ชั่ง|ตอบกลับ)"#)
    private static let declaredCount = try! NSRegularExpression(pattern:
        "(" + numberPattern + #")\s*(?:ข้อ(?:ย่อย)?|อย่าง|เรื่อง|ขั้นตอน|ประเด็น)(?:นะ|ครับ|ค่ะ|ดังนี้|ตามนี้|คือ|ได้แก่|\s)*$"#)

    private static let introduction = try! NSRegularExpression(pattern:
        #"(?:(?:สอง|สาม|สี่|ห้า|หก|[2-9])(?:อย่าง|ข้อ|เรื่อง|ขั้นตอน|ประเด็น)|ด่วน|ดังนี้|ต่อไปนี้|ตามนี้|"#
        + #"มี.{1,5}(?:ข้อ|เรื่อง|อย่าง|ขั้นตอน|ประเด็น)|งาน|เตรียม|วิธี|สรุป|ลิสต์|"#
        + #"ขั้นตอน|ต้องทำ|ฝาก|รายการ|เป้าหมาย|สิ่งที่|ช่วยจด|เตือน|อยากให้|ทำแบบนี้)"#)

    private static let remark: String = {
        let polite = #"(?:นะ|ณะ|ครับ|ค่ะ|คะ|จ้า|จ้ะ|ไหม)"#
        let end = polite + #"(?:ครับ|คะ|ค่ะ)?\s*$"#
        let contact = "(?:บอก|ทัก|โทร|ถาม|ตอบ|แจ้ง|เรียก|ติดต่อ)"
        let day = "(?:พรุ่งนี้|วันนี้|คืนนี้|เย็นนี้|มะรืนนี้)"
        let person = "(?:ผม|ฉัน|เรา|พี่|หนู|เขา|เธอ|คุณ|ทุกคน)"
        let period = "(?:วัน|อาทิตย์|สัปดาห์|เดือน)"
        return [
            #"(?:ถ้า|ท่า|หาก)(?!เรือ|ทาง|อากาศ).{2,24}?(?:ให้|งด|ค่อย|\#(contact))"#,
            #"(?:ติด|สงสัย|งง|ไม่เข้าใจ|ไม่แน่ใจ|มีปัญหา|อัน|ข้อ|หลง|หาไม่เจอ)(?:อะไร|ตรงไหน|ไหน|ก็).{0,16}?\#(contact)"#,
            #"ที่เหลือ(?:ไว้|ค่อย|ไม่|ทำ|\#(person)|\#(day))"#,
            #"รวม(?:แล้ว|ทั้งหมด|เป็น|(?:\#(numberPattern))).{0,45}(?:บาท|ร้อย|พัน|หมื่น|แสน)"#,
            #"งบ(?:ไม่เกิน|มีแค่|มีไม่เกิน).{1,60}\#(end)"#,
            #"\#(person)?(?:คิด|เห็น)?ว่า(?:ยังไง|ไง)(?:กัน)?(?:บ้าง)?(?:\#(polite)){0,2}\s*$"#,
            #"ครบ(?:หรือ)?(?:ยัง|ไหม)(?:\#(polite)){0,2}\s*$"#,
            #"\#(person)(?:รีบ|รออยู่|ต้องใช้).{0,40}\#(polite)"#,
            #"(?:ต้อง|ขอ)(?:ส่ง|เสร็จ|ได้|ให้เสร็จ)?(?:ภายใน|ก่อน).{1,60}\#(end)"#,
            #"เดด\s*(?:line|ไลน์)"#,
            #"(?<!ปี|คน|ที|อัน|อย่าง|ใบ|ครั้ง|วัน|ห้อง|เครื่อง|ข้อ|เรื่อง|ทาง|แก้ว|ขวด|ชิ้น|ตัว|เล่ม|กัน)เดียว(?:\#(person)|จะ|ไป|มา|ส่ง|โอน|โทร|ว่าง|กลับ)"#,
            #"(?:ขับรถ|ขับ|เดินทาง)ดี\s*(?:ดี|ๆ)"#,
            #"(?:ออกเดินทาง|รถออก).{1,60}\#(polite)"#,
            #"เดี๋ยว(?!นี้|เดียว|ก่อน)"#,
            #"ช่วย.{2,12}(?:ที|หน่อย)(?:\#(polite)){0,2}\s*$"#,
            #"อีก(?:\#(numberPattern))\#(period)(?:ค่อย|ไป|มา|กลับ|โทร|เจอ)"#,
            #"(?:เอา|ส่ง|เก็บ)(?:ใบเสร็จ|บิล).{0,20}(?:ได้เลย|\#(end))"#,
            #"(?:พิมพ์)?(?:ตอบกลับ|ตอบ|ทัก|โทร|แจ้ง)มาได้"#,
            #"(?:ก็)?เลย(?:ว่าจะ|คิดว่า)"#,
        ].joined(separator: "|")
    }()
    private static let closing = try! NSRegularExpression(pattern: remark + "|" +
        #"(?:จบแล้ว|จึงเรียน|ขออภัย|ขอขอบคุณ|โทษที|ฝากดูแล|ช่วยตอบ|จบแค่นี้|รับทราบแล้ว|มีคำถาม|ถ้ามีอะไร|ที่เหลือเดี๋ยว|"#
        + #"ใคร(?:ไม่)?สะดวก|ไม่แน่ใจตรงไหน|โอเคไหม|"#
        + #"เอาตามนี้|อย่าลืม|ถ้าเป็น|กลับมาจะ|แล้วค่อย|ถ้าลืม|แก้เสร็จ|ขอบคุณ(?:มาก|ครับ|ค่ะ|นะ|ทุก|ที่)|ขอบใจ|"#
        + #"ฝากด้วย|ฝากไว้ด้วย|ทั้งหมดนี้|จบรายการ|แค่นี้|เท่านี้|หมดแล้ว|ครบแล้ว|น่าจะ(?:ครบ|หมด)|ประมาณนี้|"#
        + #"โอเค(?:นะ|ครบ)|ตามนี้นะ|(?:พรุ่งนี้|อาทิตย์หน้า|สัปดาห์หน้า)?เจอกัน|เดี๋ยว(?:ผม|ฉัน|เรา|จะ|ไป|ส่ง|"#
        + #"พรุ่งนี้)|ถ้า(?:มี|ติด|สงสัย|ยังไม่ได้|"#
        + #"ใคร)|ใคร(?:มี|ติด|สงสัย)|รบกวน|ช่วยโหวต|สนใจ(?:ติดต่อ|ทัก)|เริ่มได้เลย|เสร็จแล้ว|มีผลตั้งแต่|เผื่อเวลา|ลองทำดู)"#)

    private static let identifier = try! NSRegularExpression(pattern:
        "(?:พระราม|ชั้น|ห้อง|ซอย|เบอร์|หมายเลข|วันที่|เฟส|รุ่น|บทที่|โต๊ะ|อาคาร|ประตู)\\s*(?:" + numberPattern + ")$")

    private static func splitClosing(_ body: String) -> (String, String?) {
        let range = NSRange(body.startIndex..., in: body)
        for match in closing.matches(in: body, range: range) {
            guard let index = Range(match.range, in: body)?.lowerBound else { continue }
            let before = body[..<index].trimmingCharacters(in: .whitespaces)
            if body[index...].hasPrefix("ขอบคุณ"), ["ข้อความ", "การ์ด", "จดหมาย"].contains(where: before.hasSuffix),
               body[index...].contains("ให้") { continue }
            if (before.count < 2 && !shortNouns.contains(before)) || ["และ", "แต่", "ว่า", "เพื่อ", "ไป", "ส่ง", "กล่าว", "คำ", "เขียน", "นัด", "รอ", "ภายใน", "ช่วง", "ถึง", "ให้", "ขอ", "บอก"]
                .contains(where: before.hasSuffix) { continue }
            let completion = ["เสร็จ", "ครบ", "หมด"].contains(where: body[index...].hasPrefix)
            if completion, ["ให้", "ใช้", "ทำ"].contains(where: before.hasSuffix) { continue }
            return (before, String(body[index...]))
        }
        return (body, nil)
    }

    static func propose(_ text: String) -> Proposal? {
        guard text.utf8.count <= 12_000, !text.contains(where: \.isNewline) else { return nil }
        let items = sequence(text)
        guard (2...10).contains(items.count), let first = items.first else { return nil }
        let intro = text[..<first.range.lowerBound].trimmingCharacters(in: .whitespaces)
        if intro.hasSuffix("ข้อ"), text[first.range].hasPrefix("ข้อ") {
            let before = intro.dropLast("ข้อ".count).trimmingCharacters(in: .whitespaces)
            if before.last?.isNumber != true && !(numbers + ["หลาย", "กี่"]).contains(where: before.hasSuffix) {
                return nil
            }
        }
        if ["เขียนว่า", "ยกตัวอย่างว่า", "อ้างว่า", "คำว่า", "ทำไม"].contains(where: intro.hasSuffix) { return nil }
        if let match = declaredCount.firstMatch(in: intro, range: NSRange(intro.startIndex..., in: intro)),
           let count = Range(match.range(at: 1), in: intro), number(String(intro[count])) != items.count { return nil }
        let bullet = first.ordinal == .bullet
        if bullet, text[first.range] == "ขีด", items.count == 2, !intro.isEmpty && !introduction.matches(intro) {
            return nil
        }
        if bullet, ["ใส่", "เติม", "พิมพ์", "เครื่องหมาย", "สัญลักษณ์", "คำว่า"].contains(where: intro.hasSuffix) { return nil }
        var bodies: [String] = []
        for (i, item) in items.enumerated() {
            let stop = i + 1 < items.count ? items[i + 1].range.lowerBound : text.endIndex
            var body = text[item.range.upperBound..<stop].trimmingCharacters(in: .whitespaces)
            if i + 1 < items.count, let link = ["แล้วก็", "และ"].first(where: body.hasSuffix) {
                body = body.dropLast(link.count).trimmingCharacters(in: .whitespaces)
            }
            if let link = ["ก็คือ", "คือ", "นะครับ", "นะคะ"].first(where: body.hasPrefix) {
                body = body.dropFirst(link.count).trimmingCharacters(in: .whitespaces)
            }
            guard body.count >= 2 || shortNouns.contains(body) else { return nil }
            bodies.append(body)
        }
        let joined = text.replacingOccurrences(of: " ", with: "")
        let (last, closing) = splitClosing(bodies[items.count - 1])
        bodies[items.count - 1] = last
        let actions = bodies.filter { command.matches($0) }.count
        let announced = introduction.matches(intro)
        if first.bare && !intro.isEmpty && !announced && actions < 2 { return nil }
        if items.count == 2, items[1].bare, !announced && actions < 2 { return nil }
        if ["ข้อสอบ", "คะแนน", "เฉลย", "โจทย์", "สัญญาเช่า"].contains(where: intro.contains) { return nil }
        if !bullet && text[first.range].hasPrefix("จุด") && !announced && actions < 2 { return nil }
        let bare = items.indices.filter { items[$0].bare }
        if bare.contains(where: { bodies[$0].hasPrefix("ก็") }) { return nil }
        let short = Set(bare.filter { i in
            i > 0 && items[(i + 1)...].contains { !$0.bare }
                && shortNouns.contains(bodies[i - 1]) && shortNouns.contains(bodies[i]) && bodies[i - 1] != bodies[i]
        })
        let bareActions = bare.filter { command.matches(bodies[$0]) || short.contains($0) }.count
        for i in bare where !command.matches(bodies[i]) && !short.contains(i) {
            if bodies[i].count < 4 { return nil }
            if i > 0, bodies[i - 1].count < 4, bodies[i].count <= 4 { return nil }
            if i > 0, shortNouns.contains(bodies[i - 1]), items.last?.ordinal == .last { return nil }
        }
        if bodies.filter({ $0.contains("คะแนน") }).count >= 2 { return nil }
        if bodies.allSatisfy({ ["ถูก", "ผิด", "ตอบ", "ข้าม", "ได้คะแนน", "ผ่าน", "ไม่ผ่าน", "ยังไม่"].contains(where: $0.hasPrefix) }) { return nil }
        if bullet && items.contains(where: {
            let left = text[..<$0.range.lowerBound].suffix(24).trimmingCharacters(in: .whitespaces)
            return text[$0.range] == "ขีด" && !identifier.matches(left) && (left.last?.isNumber == true || (numbers + ["ครึ่ง", "ไม้"]).contains(where: left.hasSuffix))
        }) { return nil }
        let linked = bodies.contains { afterMarker.matches($0) } || bodies.dropLast().contains { body in
            if body.hasSuffix("ของ") && command.matches(body) { return false }
            return beforeMarker.matches(body)
        }
        let flags = [
            bullet, intro.isEmpty, announced, reference.matches(joined),
            !bare.isEmpty, bare.count >= 2, bareActions < bare.count, bareActions >= 2,
            items.last?.ordinal == .last, items.contains { $0.ordinal == .next },
            items.count >= 3, items.count >= 4, linked,
            bodies.allSatisfy { $0.count >= 4 }, actions == items.count,
            closing != nil, actions >= 2, first.bare, items.allSatisfy { text[$0.range].hasPrefix("ข้อ") },
            ["อ่าน", "ดู", "ตอบ", "ทำ", "และ", "กับ", "ตาม", "เทียบ", "เลือก"].contains(where: intro.hasSuffix)
        ]
        let features = flags.map { $0 ? 1.0 : 0.0 }
        var lines = intro.isEmpty ? [] : [intro]
        for (i, body) in bodies.enumerated() {
            lines.append((bullet ? "• " : "\(i + 1). ") + body)
        }
        if let closing { lines.append(closing) }
        return Proposal(text: lines.joined(separator: "\n"), features: features)
    }
}

private extension NSRegularExpression {
    func matches(_ text: String) -> Bool {
        firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
