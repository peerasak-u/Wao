import Foundation

/// Turns a dictation that counts things off aloud (ข้อแรก ... สอง ... ข้อสุดท้าย, or ขีด ... ขีด ...) into lines that
/// start with "1. " or "• ". Anything else, and any list it is unsure of, comes back exactly as it was.
enum SpokenList {
    /// Dictations are rarely over a minute. Far longer text is more than the network was trained on.
    static let longest = 3000

    static func format(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count <= longest, !text.contains(where: \.isNewline), let model = SpokenListModel.bundled(),
              let (margin, tags) = best(scalars, model(scalars)), margin > model.threshold else { return text }
        return render(scalars, tags)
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

    private static func render(_ text: [Unicode.Scalar], _ tags: [Tag]) -> String {
        func trimmed(_ range: Range<Int>) -> String {
            var line = String.UnicodeScalarView()
            line.append(contentsOf: text[range])
            return String(line).trimmingCharacters(in: .whitespaces)
        }
        let starts = tags.indices.filter { tags[$0].starts && tags[$0] != .item }
        var lines = [trimmed(0..<starts[0])]
        for (count, start) in starts.enumerated() {
            let stop = count + 1 < starts.count ? starts[count + 1] : text.count
            let body = tags[start..<stop].firstIndex(of: .item) ?? start
            lines.append((tags[start] == .number ? "\(count + 1). " : tags[start] == .bullet ? "• " : "") + trimmed(body..<stop))
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
