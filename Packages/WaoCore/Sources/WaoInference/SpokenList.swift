import Foundation

/// Turns a dictation that counts things off aloud (ข้อแรก ... สอง ... ข้อสุดท้าย, or ขีด ... ขีด ...) into lines that
/// start with "1. " or "• ". Anything else, and any list it is unsure of, comes back exactly as it was.
enum SpokenList {
    /// Dictations are rarely over a minute. Far longer text is more than the network was trained on.
    static let longest = 3000

    static func format(_ text: String) -> String {
        guard let model = SpokenListModel.bundled() else { return text }
        return candidate(text, model: model, cutoffs: [5, model.threshold, 7])
    }

    /// The first character of every part has a tag of its own, an odd one.
    enum Tag: Int {
        case text, number, numberRest, bullet, bulletRest, item, itemRest, ending, endingRest
        var starts: Bool { rawValue % 2 == 1 }
    }

    /// A list is a path through these states, one per character. A state knows the item's place, so that there are at
    /// least two items and the second one can't be called ข้อสาม. The last place of each kind stands for all later ones.
    private struct State {
        let tag: Tag, place: Int, before: [Int]
    }

    private static let places: [(tag: Tag, rest: Tag, last: Int)] = [(.number, .numberRest, 12), (.bullet, .bulletRest, 2)]
    private static let states: [State] = {
        var states = [State(tag: .text, place: 0, before: [0])], done: [Int] = []
        for (tag, rest, last) in places {
            for place in 1...last {
                let first = states.count, item = [first + 2, first + 3]
                let before = place == 1 ? [0] : [first - 2, first - 1] + (place == last ? item : [])
                states += [State(tag: tag, place: place, before: before), State(tag: rest, place: place, before: [first, first + 1]),
                           State(tag: .item, place: place, before: [first, first + 1]), State(tag: .itemRest, place: place, before: item)]
                if place > 1 { done += item }
            }
        }
        let ending = states.count
        return states + [State(tag: .ending, place: 0, before: done), State(tag: .endingRest, place: 0, before: [ending, ending + 1])]
    }()

    /// The likeliest list in `text` and by how much it beats no list at all. `scores` holds `SpokenListModel.tags` per
    /// character.
    static func best(_ text: [Unicode.Scalar], _ scores: [Float]) -> (margin: Float, tags: [Tag])? {
        guard !text.isEmpty else { return nil }
        let named = numbers(text)
        func score(_ i: Int, _ state: State) -> Float {
            if state.tag.starts && hangs(text[i]) { return -.infinity }
            if state.tag == .number || state.tag == .numberRest, state.place < places[0].last,
               let allowed = named[i], !allowed.contains(state.place) { return -.infinity }
            return scores[i * SpokenListModel.tags + state.tag.rawValue]
        }
        var sum = states.map { $0.before == [0] ? score(0, $0) : -.infinity }
        var from: [[Int]] = []
        for i in text.indices.dropFirst() {
            let previous = states.map { state in state.before.max { sum[$0] < sum[$1] }! }
            from.append(previous)
            sum = states.indices.map { sum[previous[$0]] + score(i, states[$0]) }
        }
        let ending = states.count - 2
        var state = (states[ending].before + [ending, ending + 1]).max { sum[$0] < sum[$1] }!
        let margin = sum[state] - sum[0]
        guard margin.isFinite else { return nil }
        var tags = [states[state].tag]
        for previous in from.reversed() {
            state = previous[state]
            tags.append(states[state].tag)
        }
        return (margin, tags.reversed())
    }

    /// Spoken numbers, longest first, and the places in a list they can name. สิบสองคน may be the tenth item, about two
    /// people.
    private static let said: [(word: [Unicode.Scalar], places: [Int])] = {
        let ones = ["หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า"]
        let words = [("สิบเอ็ด", [11])] + ones.enumerated().dropFirst().map { ("สิบ" + $1, [10, 11 + $0]) }
            + [("สิบ", [10]), ("แรก", [1])] + ones.enumerated().map { ($1, [$0 + 1]) }
        return words.map { (Array($0.unicodeScalars), $1) }
    }()
    private static let takenBack = ["เอย", "เอ้ย", "เอ๊ย", "อ้ย", "อ๊ย", "เฮ้ย", "อุ๊ย", "เอ่อ", "ไม่ใช", "ไม่สิ", "ไม่ไม่", "โทษที", "ขอโทษ"]
        .map { Array($0.unicodeScalars) }
    private static let another = Array("อีก".unicodeScalars)

    /// Where `text` has a number, and the places in a list it can name. A number taken back (ข้อสาม เอ้ย ข้อสอง) or meaning
    /// one more (อีกข้อหนึ่ง) names none.
    private static func numbers(_ text: [Unicode.Scalar]) -> [Int: [Int]] {
        var found: [Int: [Int]] = [:]
        var i = 0
        while i < text.count {
            let rest = text[i...]
            let digits = rest.prefix { $0.properties.numericType == .decimal }.map { Int($0.properties.numericValue!) }
            let word = digits.isEmpty ? said.first { rest.starts(with: $0.word) } : nil
            guard let places = word?.places ?? (digits.isEmpty ? nil : [digits.prefix(6).reduce(0) { $0 * 10 + $1 }]) else {
                i += 1
                continue
            }
            let after = text[(i + (word?.word.count ?? digits.count))...], next = after.first == " " ? after.dropFirst() : after
            let before = text[max(0, i - 12)..<i]
            let oneMore = places == [1] && rest.first != "แ" && before.indices.contains { before[$0...].starts(with: another) }
            if !oneMore, !takenBack.contains(where: next.starts(with:)) { found[i] = places }
            i = after.startIndex
        }
        return found
    }

    /// A vowel sign or tone mark belongs to the letter before it, so nothing starts there.
    private static func hangs(_ c: Unicode.Scalar) -> Bool {
        (0x0E30...0x0E3A).contains(c.value) || (0x0E47...0x0E4E).contains(c.value)
    }

    private static func summaryAfterQuestion(_ text: [Unicode.Scalar], _ last: Int) -> Int? {
        let tail = String(String.UnicodeScalarView(text[last...]))
        for condition in tail.ranges(of: "ถ้า") {
            let question = tail[..<condition.lowerBound].trimmingCharacters(in: .whitespaces)
            guard ["ไหม", "มั้ย", "หรือเปล่า", "หรือยัง"].contains(where: question.hasSuffix) else { continue }
            let clause = tail[condition.lowerBound...].prefix(32)
            guard let noun = clause.firstRange(of: "ข้อ"),
                  !clause[noun.upperBound...].hasPrefix("มูล") else { continue }
            let qualifier = clause[..<noun.lowerBound]
            if ["ครบ", "ผ่าน", "ขาด"].contains(where: { qualifier.contains($0) }) {
                return last + tail[..<condition.lowerBound].unicodeScalars.count
            }
        }
        return nil
    }

    private static func render(_ text: [Unicode.Scalar], _ tags: [Tag]) -> String {
        func trimmed(_ range: Range<Int>) -> String {
            var line = String.UnicodeScalarView()
            line.append(contentsOf: text[range])
            return String(line).trimmingCharacters(in: .whitespaces)
        }
        var starts = tags.indices.filter { tags[$0].starts && tags[$0] != .item }
        if let last = tags.lastIndex(of: .item), let closing = summaryAfterQuestion(text, last) {
            if let previous = starts.last, tags[previous] == .ending { starts.removeLast() }
            starts.append(closing)
        }
        var lines = [trimmed(0..<starts[0])]
        for (count, start) in starts.enumerated() {
            let stop = count + 1 < starts.count ? starts[count + 1] : text.count
            let body = tags[start..<stop].firstIndex(of: .item) ?? start
            lines.append((tags[start] == .number ? "\(count + 1). " : tags[start] == .bullet ? "• " : "") + trimmed(body..<stop))
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension SpokenList {
    static func candidate(_ text: String, model: SpokenListModel, cutoffs: [Float]) -> String {
        let x = Array(text.unicodeScalars)
        guard !x.isEmpty, x.count <= longest, !text.contains(where: \.isNewline) else { return text }
        let scores = model(x)
        guard let (margin, tags) = alignedPath(x, scores) else { return text }
        var items = tags.indices.filter { tags[$0] == .item }
        let cues = tags.indices.filter { tags[$0] == .number || tags[$0] == .bullet }
        guard items.count >= 2, items.count == cues.count else { return text }
        let intro = String(String.UnicodeScalarView(x[..<cues[0]])).trimmingCharacters(in: .whitespaces)
        if ["คำว่า", "ตัวอย่างว่า", "เขียนว่า", "พูดว่า", "พิมพ์ว่า"].contains(where: intro.hasSuffix) { return text }
        let threshold: Float
        if tags[cues[0]] == .bullet {
            threshold = cutoffs[2]
        } else if items.count == 2 {
            let pair = spans(x, cues, items)
            let parallel = ["ข้อ", "เรื่อง", "ประเด็น", "ทาง", "เหตุผล", "วิธี", "อย่าง"].contains { noun in
                pair.allSatisfy { $0.hasPrefix(noun) }
                    && (intro.isEmpty || intro.hasSuffix("สอง" + noun) || intro.hasSuffix("ให้เลือก"))
            }
            threshold = parallel ? min(cutoffs[0], 1) : cutoffs[0]
        } else {
            threshold = cutoffs[1]
        }
        guard margin > threshold else { return text }
        var adjusted = tags
        if tags[cues[0]] == .number {
            guard !reference(x, cues, items) else { return text }
            preservePrefix(x, cues, items, &adjusted)
            keepModifier(x, adjusted.indices.filter { adjusted[$0] == .number }, items, &adjusted)
            recoverRepeatedNumber(x, cues, items, &adjusted)
        } else {
            guard let consistent = consistentBullets(x, tags) else { return text }
            adjusted = consistent
        }
        let originalLast = items[items.count - 1]
        items = adjusted.indices.filter { adjusted[$0] == .item }
        let markers = adjusted.indices.filter { adjusted[$0] == .number || adjusted[$0] == .bullet }
        let lengths = zip(markers.dropFirst(), items).map { $0.0 - $0.1 }.sorted()
        let typical = max(3, lengths[lengths.count / 2])
        let last = items[items.count - 1]
        func prior(_ i: Int) -> Float { -2 * max(0, log(Float(i - last) / Float(typical)) - 0.4) }
        var bestScore = prior(x.count)
        var cut = x.count
        var tail: Float = 0
        for i in (last + 1..<x.count).reversed() {
            let offset = i * SpokenListModel.tags
            let body = scores[offset + Tag.itemRest.rawValue]
            if i > originalLast && !hangs(x[i]) && x[i] != " " {
                let value =
                    tail + scores[offset + Tag.ending.rawValue] - body + prior(i) - 0.5 + (x[i - 1] == " " ? 3 : 0)
                if value > bestScore {
                    bestScore = value
                    cut = i
                }
            }
            tail += scores[offset + Tag.endingRest.rawValue] - body
        }
        for i in last + 1..<x.count {
            adjusted[i] = i < cut ? .itemRest : i == cut ? .ending : .endingRest
        }
        return render(x, adjusted)
    }

    private static let ordinals = ["หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า", "สิบ"]

    private static func alignedPath(_ x: [Unicode.Scalar], _ scores: [Float]) -> (Float, [Tag])? {
        guard let path = best(x, scores), path.margin > -2 else { return nil }
        var anchors: [(start: Int, end: Int)] = []
        for i in x.indices where x[i] == "ข" && x[i...].starts(with: "ข้อ".unicodeScalars) {
            guard anchors.count < ordinals.count else { return path }
            let number = ordinals[anchors.count]
            let names = [number, "ที่" + number, anchors.isEmpty ? "แรก" : "สุดท้าย"]
            let suffix = x[(i + "ข้อ".unicodeScalars.count)...]
            guard let name = names.first(where: { suffix.starts(with: $0.unicodeScalars) }) else { continue }
            let end = i + "ข้อ".unicodeScalars.count + name.unicodeScalars.count
            guard end < x.count, !hangs(x[end]), i > (anchors.last?.end ?? -1) else { return path }
            anchors.append((i, end))
            if name == "สุดท้าย" { break }
        }
        guard anchors.count >= 3, anchors.contains(where: { path.tags[$0.start] != .number }) else { return path }
        var evidence = scores
        for anchor in anchors {
            evidence[anchor.start * SpokenListModel.tags + Tag.number.rawValue] += 3
            evidence[anchor.end * SpokenListModel.tags + Tag.item.rawValue] += 1.5
        }
        guard let retry = best(x, evidence), anchors.allSatisfy({ retry.tags[$0.start] == .number }) else {
            return path
        }
        return retry
    }

    private static func recoverRepeatedNumber(_ x: [Unicode.Scalar], _ cues: [Int], _ items: [Int], _ tags: inout [Tag])
    {
        guard cues.count <= ordinals.count, let last = cues.last, let body = items.last else { return }
        let cue = String(String.UnicodeScalarView(x[last..<body])).trimmingCharacters(in: .whitespaces)
        guard cue == "ข้อสุดท้าย" || cue == "ข้อถัดไป" else { return }
        let word = Array(ordinals[cues.count - 1].unicodeScalars)
        let previous = items[items.count - 2]..<last
        let matches = previous.filter { x[$0..<last].starts(with: word) }
        guard matches.count == 2, matches[0] > previous.lowerBound else { return }
        let start = matches[1]
        let after = start + word.count
        guard matches[0] + word.count < start, after < last else { return }
        let unit = String(String.UnicodeScalarView(x[matches[0] + word.count..<start])).trimmingCharacters(
            in: .whitespaces)
        guard ["ฉบับ", "ใบ", "ชุด", "ขวด", "กล่อง", "ไฟล์", "เล่ม", "ตัว", "แผ่น", "รายการ", "คน", "ลูก", "แผง"].contains(unit)
        else { return }
        let rest = String(String.UnicodeScalarView(x[after..<last]))
        guard
            ["ไป", "รับ", "โทร", "รอ", "ทำ", "ส่ง", "เช็ก", "ซื้อ", "ตรวจ", "จ่าย", "เตรียม", "เก็บ", "เลือก", "เปิด", "ปิด", "นัด"]
                .contains(where: rest.hasPrefix)
        else { return }
        tags[start] = .number
        for j in start + 1..<after { tags[j] = .numberRest }
        tags[after] = .item
    }

    private static func spans(_ x: [Unicode.Scalar], _ cues: [Int], _ items: [Int]) -> [String] {
        zip(cues, items).map { a, b in
            String(String.UnicodeScalarView(x[a..<b])).trimmingCharacters(in: .whitespaces)
        }
    }

    private static func reference(_ x: [Unicode.Scalar], _ cues: [Int], _ bodies: [Int]) -> Bool {
        let opening = String(String.UnicodeScalarView(x[..<cues[0]])).trimmingCharacters(in: .whitespaces)
        let explicit = ["ดังนี้", "ตามนี้", "แบ่ง", "ลิสต์", "รายการ", "ช่วยจด", "สรุป", "แผน", "ตาราง", "นัดหมาย"]
        if explicit.contains(where: opening.contains) { return false }
        let spans = Self.spans(x, cues, bodies)
        let calendar = ["วัน", "คืน", "เดือน", "ปี", "รอบ", "นัด", "ครั้ง", "ตอน"]
        if calendar.contains(where: { noun in spans.allSatisfy { $0.hasPrefix(noun) } }) { return true }
        if spans.count == 2, spans.allSatisfy({ $0.hasPrefix("คน") }), opening.hasSuffix("คน") { return true }
        if spans.allSatisfy({ $0.hasSuffix("คือ") })
            && bodies.allSatisfy({ x[$0...].starts(with: "อะไร".unicodeScalars) })
        {
            return true
        }
        if spans[0] == "หนึ่ง", spans[1] == "สอง" {
            let object = ["เกียร์", "ชั้น", "ห้อง", "ซอย", "สาย", "เบอร์", "มาตรา", "หน้า"]
            let first = String(String.UnicodeScalarView(x[bodies[0]..<cues[1]])).trimmingCharacters(in: .whitespaces)
            return object.contains { opening.hasSuffix($0) && first.hasSuffix($0) }
        }
        return false
    }

    private static func keepModifier(_ x: [Unicode.Scalar], _ cues: [Int], _ items: [Int], _ tags: inout [Tag]) {
        guard cues.count >= 3, let start = cues.last, let item = items.last else { return }
        let marker = String(String.UnicodeScalarView(x[start..<item])).trimmingCharacters(in: .whitespaces)
        let previous = String(String.UnicodeScalarView(x[items[items.count - 2]..<start])).trimmingCharacters(
            in: .whitespaces)
        let rest = String(String.UnicodeScalarView(x[item...])).trimmingCharacters(in: .whitespaces)
        let modified =
            ["สุดท้าย", "ถัดไป", "ต่อไป"].contains(marker)
            && ["ไฟล์", "หน้า", "เล่ม", "ชุด", "ฉบับ", "บรรทัด", "รอบ", "วัน", "คน", "ห้อง"].contains(where: previous.hasSuffix)
            && ["ให้", "ที่", "แล้ว", "ด้วย", "ก่อน", "ของ", "จาก", "ไป"].contains(where: rest.hasPrefix)
        let amount =
            ["สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า", "สิบ", String(cues.count)].contains(marker)
            && ["โครงการ", "ดาว", "ขวด", "กล่อง", "ชุด", "ไฟล์", "รอบ", "แผ่น", "ใบ", "เล่ม", "คน", "รายการ", "สาขา"]
                .contains { unit in
                    guard rest.hasPrefix(unit) else { return false }
                    let after = rest.dropFirst(unit.count).trimmingCharacters(in: .whitespaces)
                    return after.isEmpty
                        || ["ให้", "ด้วย", "ก่อน", "เท่านั้น", "ก็พอ", "นะ", "ครับ", "ค่ะ"].contains(where: after.hasPrefix)
                }
        if modified || amount {
            for i in start...item { tags[i] = .itemRest }
        }
    }

    private static func consistentBullets(_ x: [Unicode.Scalar], _ tags: [Tag]) -> [Tag]? {
        let starts = tags.indices.filter { tags[$0] == .bullet }
        let bodies = tags.indices.filter { tags[$0] == .item }
        let cues = Self.spans(x, starts, bodies)
        if starts.allSatisfy({ x[$0...].starts(with: "แดชบอร์ด".unicodeScalars) }) { return nil }
        if cues.allSatisfy({ $0 == "ขีด" }) {
            let quantities = ["ครึ่ง", "หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า", "สิบ"]
            if starts.allSatisfy({ start in
                let before = String(String.UnicodeScalarView(x[..<start].suffix(10))).trimmingCharacters(
                    in: .whitespaces)
                return quantities.contains(where: before.hasSuffix) || before.last?.isNumber == true
            }) {
                return nil
            }
        }
        guard cues.count >= 3, cues[0] == cues[1], ["ขีด", "จุด", "แดช", "ดอกจัน", "bullet"].contains(cues[0])
        else { return tags }
        var result = tags
        for i in 2..<cues.count where !cues[i].contains(cues[0]) && cues[i].first != cues[0].first {
            for j in starts[i]...bodies[i] { result[j] = .itemRest }
        }
        return result
    }

    private static func preservePrefix(_ x: [Unicode.Scalar], _ cues: [Int], _ items: [Int], _ tags: inout [Tag]) {
        let numbers = ordinals
        guard cues.count <= numbers.count else { return }
        let spans = Self.spans(x, cues, items)
        let stems = spans.indices.map { i -> String in
            let endings = ["ที่" + numbers[i], numbers[i], "สุดท้าย", "ถัดไป", "ต่อไป", "ต่อมา", "ถัดมา", "แรก"]
            guard let suffix = endings.first(where: spans[i].hasSuffix) else { return "" }
            return String(spans[i].dropLast(suffix.count))
        }
        let bare = zip(spans, numbers).contains { $0 == $1 }
        let joiners = ["และ", "แล้ว", "แล้วก็", "ส่วน", "หัว", "กับ", "ต่อด้วย"]
        let nouns = [
            "ขั้นตอน", "หัวข้อ", "ข้อ", "อย่าง", "เรื่อง", "อัน", "งาน", "ประเด็น", "ลำดับ", "ข้อถัดไป", "ขั้น", "อันดับ", "เบอร์", "ตัว",
            "เหตุผล", "วัน", "คน", "ประการ", "จุด",
        ]
        for i in cues.indices {
            let stem = stems[i]
            guard !stem.isEmpty, !spans.indices.contains(where: { $0 != i && spans[$0].hasPrefix(stem) }),
                !["เอ้ย", "เอย", "เอ๊ย", "โทษ", "เอ่อ", "ไม่ใช่"].contains(where: stem.contains)
            else { continue }
            let extra: String
            if let repeated = stems.filter({ !$0.isEmpty && $0 != stem && stem.hasSuffix($0) }).max(by: {
                $0.count < $1.count
            }) {
                extra = String(stem.dropLast(repeated.count))
                guard extra.unicodeScalars.count >= 2, i != 0 || extra != repeated else { continue }
            } else {
                guard i > 0, bare, spans[i].hasSuffix(numbers[i]), !spans[i].hasSuffix("ที่" + numbers[i]),
                    !nouns.contains(stem)
                else { continue }
                extra = stem
            }
            let cut = cues[i] + extra.unicodeScalars.count
            guard cut < items[i], !joiners.contains(extra), !hangs(x[cut]) else { continue }
            for j in cues[i]..<cut { tags[j] = i == 0 ? .text : .itemRest }
            tags[cut] = .number
        }
    }
}
