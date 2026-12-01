import Foundation

/// A keyword the engine heard, and the stretch of the plain transcript it stands for, in Unicode scalars.
public struct KeywordHit: Decodable, Equatable, Sendable {
    public let text: String
    /// The spoken form or alias that matched, when it is not `text` itself.
    public let spoken: String?
    public let score: Double
    public let span: Range<Int>?

    public init(text: String, spoken: String? = nil, score: Double = 1, span: Range<Int>?) {
        self.text = text
        self.spoken = spoken
        self.score = score
        self.span = span
    }

    private enum CodingKeys: String, CodingKey { case text, spoken, score, span }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        spoken = try c.decodeIfPresent(String.self, forKey: .spoken)
        score = try c.decode(Double.self, forKey: .score)
        span = try c.decodeIfPresent([Int].self, forKey: .span).flatMap { s in
            s.count == 2 && 0 <= s[0] && s[0] <= s[1] ? s[0]..<s[1] : nil
        }
    }
}

/// Writes keywords into a transcript. The engine's own splice joins them to the Thai around them
/// ("เข้าcontentของ") and its spans sometimes cut through a syllable ("implement" over "อิมพลีเมนต์ท" of
/// "อิมพลีเมนต์ทุกนโยบาย" leaves "implementุกนโยบาย"), so the spans are first moved to where a syllable may be cut.
public enum KeywordSplice {
    public static func apply(_ hits: [KeywordHit], to base: String) -> String {
        let text = Array(base.unicodeScalars)
        var edits: [(span: Range<Int>, text: String)] = []
        var end = 0
        for hit in hits.sorted(by: { ($0.span?.lowerBound ?? 0, $0.span?.upperBound ?? 0) < ($1.span?.lowerBound ?? 0, $1.span?.upperBound ?? 0) }) {
            // As the engine does, the earlier of two that overlap is the one written.
            guard let span = hit.span, span.upperBound <= text.count, span.lowerBound >= end else { continue }
            let whole = wholeSyllables(span, in: text, from: end)
            edits.append((whole, hit.text))
            end = whole.upperBound
        }

        var out = String.UnicodeScalarView()
        func append(_ piece: some Sequence<Unicode.Scalar>, spaced: Bool) {
            var first = true
            for c in piece {
                if first, spaced, let last = out.last, needsSpace(last, c) { out.append(" ") }
                first = false
                out.append(c)
            }
        }
        var at = 0
        for edit in edits {
            append(text[at..<edit.span.lowerBound], spaced: at > 0)
            append(edit.text.unicodeScalars, spaced: true)
            at = edit.span.upperBound
        }
        append(text[at...], spaced: at > 0)
        return String(out)
    }

    /// The span with both edges moved off the inside of a Thai syllable: what it half covers at its end goes back
    /// to the word after it, what it half covers at its start goes back to the word before.
    static func wholeSyllables(_ span: Range<Int>, in text: [Unicode.Scalar], from floor: Int) -> Range<Int> {
        var (start, end) = (span.lowerBound, span.upperBound)
        // An insertion only must not land inside a syllable.
        if start == end {
            while end < text.count, hangs(text[end]) { end += 1 }
            return end..<end
        }
        while start < end, start > 0, hangs(text[start]) { start += 1 }
        // "เ" left before the keyword lost its consonant to it, so it was the keyword's first vowel.
        if start > floor, leads(text[start - 1]) { start -= 1 }

        if end < text.count, hangs(text[end]) {
            var syllable = end
            while syllable > start, hangs(text[syllable - 1]) { syllable -= 1 }
            syllable -= 1
            if syllable > start, leads(text[syllable - 1]) { syllable -= 1 }
            if syllable > start, text[syllable].isThai, text[end] != thanthakhat {
                end = syllable
            } else {
                // A silenced consonant ends the word the keyword replaces; and a keyword never gives back everything.
                while end < text.count, hangs(text[end]) { end += 1 }
            }
        }
        while end - 1 > start, end < text.count, leads(text[end - 1]) { end -= 1 }
        // No word starts with a silenced consonant ("ต์", "กซ์"), so one is the tail of what the keyword replaces.
        for tail in 1...2 where end + tail < text.count && text[end + tail] == thanthakhat && text[end..<(end + tail)].allSatisfy(isConsonant) {
            end += tail + 1
            break
        }
        return min(start, end)..<end
    }

    private static let thanthakhat: Unicode.Scalar = "\u{0E4C}"

    /// Vowels and marks that cannot stand without a consonant before them.
    private static func hangs(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x0E30...0x0E3A, 0x0E45, 0x0E47...0x0E4E: true
        default: false
        }
    }

    private static func isConsonant(_ c: Unicode.Scalar) -> Bool { (0x0E01...0x0E2E).contains(c.value) }

    /// Vowels written before their consonant.
    private static func leads(_ c: Unicode.Scalar) -> Bool { (0x0E40...0x0E44).contains(c.value) }

    private static func needsSpace(_ a: Unicode.Scalar, _ b: Unicode.Scalar) -> Bool {
        // Symbols count with the Latin word they end ("C++"), but punctuation around a keyword stays against it.
        func latin(_ c: Unicode.Scalar) -> Bool { c.isASCIIAlphanumeric || c == "+" || c == "#" }
        return (latin(a) && b.isThai) || (a.isThai && latin(b)) || (a.isASCIIAlphanumeric && b.isASCIIAlphanumeric)
    }
}
