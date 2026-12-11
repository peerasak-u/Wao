import SwiftUI

/// One word of the words heard so far, with the space or punctuation before it, and when it starts to rise.
struct RisingWord: Equatable {
    let text: String
    let born: Date

    /// Space between the starts of the words of one update, so they rise one after another.
    static let stagger: TimeInterval = 0.07
    /// However many words one update brings, the last starts rising within this.
    static let longestStagger: TimeInterval = 0.5
    /// How long one word takes to rise into place.
    static let duration: TimeInterval = 0.45

    /// Splits `text` into words, Thai included. A word the recognizer already showed keeps its time, so a preview
    /// that only adds to the end, or rewrites a word in the middle, sends up only what is new.
    static func update(_ old: [RisingWord], to text: String, at now: Date) -> [RisingWord] {
        let new = Words.split(text)
        let kept = Words.matches(old.map(\.text), new)
        let fresh = new.indices.filter { kept[$0] == nil }
        let step = min(stagger, longestStagger / Double(max(fresh.count - 1, 1)))
        var order = 0
        return new.indices.map { i in
            if let j = kept[i] { return RisingWord(text: new[i], born: old[j].born) }
            defer { order += 1 }
            return RisingWord(text: new[i], born: now.addingTimeInterval(Double(order) * step))
        }
    }
}

@available(macOS 15, *)
struct Born: TextAttribute {
    let date: Date
}

/// Draws each word marked `Born` rising from below into place while it fades in and comes into focus.
@available(macOS 15, *)
struct RisingWords: TextRenderer {
    private static let rise: CGFloat = 10
    private static let blur: CGFloat = 3

    let now: Date

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for run in layout.flatMap({ $0 }) {
            guard let born = run[Born.self]?.date else {
                context.draw(run)
                continue
            }
            let progress = min(max(now.timeIntervalSince(born) / RisingWord.duration, 0), 1)
            let eased = 1 - pow(1 - progress, 3)
            guard eased > 0 else { continue }
            var copy = context
            copy.opacity = eased
            copy.translateBy(x: 0, y: (1 - eased) * Self.rise)
            if eased < 1 { copy.addFilter(.blur(radius: (1 - eased) * Self.blur)) }
            copy.draw(run)
        }
    }
}
