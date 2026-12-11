import Foundation

/// The words of a transcript, Thai included, for showing it as it grows.
enum Words {
    /// Each word runs from the end of the word before it to its own end, so a space or comma belongs to the word
    /// after it and a word already shown stays the same when the next one arrives. The rest joins the last word.
    static func split(_ text: String) -> [String] {
        var ends: [String.Index] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            ends.append(range.upperBound)
        }
        guard !ends.isEmpty else { return text.isEmpty ? [] : [text] }
        ends[ends.count - 1] = text.endIndex
        return zip([text.startIndex] + ends.dropLast(), ends).map { String(text[$0..<$1]) }
    }

    /// The words heard so far: `shown`, with its end replaced by `window`, a fresh transcript of only the last
    /// seconds of the recording. Words that slid out of the window stay. Where the two overlap, the window wins.
    static func stitch(_ shown: String, _ window: String) -> String {
        let old = split(shown), new = split(window)
        guard !old.isEmpty else { return window }
        guard !new.isEmpty else { return shown }
        // Only the end of what was shown can be in the window; a short word said much earlier must not anchor it.
        let from = max(0, old.count - new.count - 8)
        let pairs = matches(old[from...].map(key), new.map(key))
        guard let first = pairs.keys.min() else { return join(shown, window) }
        // The window starts where the shown words end, give or take a word it caught halfway. Matches further in
        // count only when most of the window matches; a few common words alone mean the window is all new speech.
        guard first <= 2 || pairs.count * 2 >= new.count else { return join(shown, window) }
        let start = from + pairs[first]!
        let lead = old[start].prefix(while: \.isWhitespace)
        return old[..<start].joined() + lead + new[first].drop(while: \.isWhitespace) + new[(first + 1)...].joined()
    }

    /// For each index of `new`, the index of the same word in `old`, along their longest common subsequence.
    static func matches(_ old: [String], _ new: [String]) -> [Int: Int] {
        // The words before the first difference match one to one, which keeps a long transcript cheap.
        var head = 0
        while head < old.count, head < new.count, old[head] == new[head] { head += 1 }
        var result = Dictionary(uniqueKeysWithValues: (0..<head).map { ($0, $0) })
        let a = Array(old[head...]), b = Array(new[head...])
        guard !a.isEmpty, !b.isEmpty else { return result }
        var length = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                length[i][j] = a[i] == b[j] ? length[i + 1][j + 1] + 1 : max(length[i + 1][j], length[i][j + 1])
            }
        }
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                result[head + j] = head + i
                i += 1
                j += 1
            } else if length[i + 1][j] >= length[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return result
    }

    /// A word without the space or punctuation around it, so the window's first word, which has no space before
    /// it, matches the same word in what was shown.
    private static func key(_ word: String) -> String {
        word.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    /// Thai runs words together; Latin words and numbers need a space between them.
    private static func join(_ first: String, _ second: String) -> String {
        guard let end = first.last, let start = second.first, !end.isWhitespace, !start.isWhitespace,
              !isThai(end), !isThai(start) else { return first + second }
        return first + " " + second
    }

    private static func isThai(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { (0x0E00...0x0E7F).contains($0.value) } ?? false
    }
}
