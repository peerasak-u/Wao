import Foundation

/// One word of the vocabulary book: what to write, and optionally the Thai forms it is said in.
public struct KeywordEntry: Hashable, Codable, Sendable {
    public let text: String
    public let spoken: [String]

    public init(text: String, spoken: [String] = []) {
        self.text = text
        self.spoken = spoken
    }

    /// `Linux` or `Linux = ลินุกซ์ | ลีนุกซ์`. Only Thai forms count, so a word that has an equals sign of its own
    /// stays as it is.
    public init(word: String) {
        let parts = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let text = parts[0].trimmingCharacters(in: .whitespaces)
        let forms = parts.count < 2 ? [] : parts[1].split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !text.isEmpty, !forms.isEmpty, forms.allSatisfy({ $0.unicodeScalars.contains(where: \.isThai) }) {
            self.init(text: text, spoken: forms)
        } else {
            self.init(text: word)
        }
    }
}

extension VocabularyBook {
    /// The enabled words as entries, one per spelling, with the spoken forms of all its lines.
    public var entries: [KeywordEntry] {
        var order: [String] = []
        var byKey: [String: KeywordEntry] = [:]
        for entry in effectiveWords.map(KeywordEntry.init(word:)) {
            let key = entry.text.lowercased()
            if let known = byKey[key] {
                byKey[key] = KeywordEntry(text: known.text, spoken: known.spoken + entry.spoken.filter { !known.spoken.contains($0) })
            } else {
                order.append(key)
                byKey[key] = entry
            }
        }
        return order.map { byKey[$0]! }
    }

    public var lexicon: Lexicon { Lexicon(entries: entries) }
}

/// What a recognizer favours and how its text is cleaned up, from the same words.
public struct Lexicon: Sendable {
    public let entries: [KeywordEntry]
    public let hotwords: Hotwords
    public let cleanup: TextCleanup

    public init(entries: [KeywordEntry], cleanup: TextCleanup? = nil) {
        self.entries = entries
        hotwords = Hotwords(words: entries.map(\.text))
        self.cleanup = cleanup ?? TextCleanup(hotwords: hotwords, corrections: .bundled)
    }
}
