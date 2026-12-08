import Foundation

/// A character key: what it types unshifted and shifted, and on the iPad what its position types on the numbers page.
public struct CharacterKey: Equatable, Hashable, Sendable {
    public let output: String
    public let shifted: String
    /// Only the iPad's keys have it: there the cap shows the next layer up in small grey, and a flick down types it.
    public let symbol: String?

    init(output: String, shifted: String, symbol: String? = nil) {
        self.output = output
        self.shifted = shifted
        self.symbol = symbol
    }

    public func text(shifted isShifted: Bool) -> String { isShifted ? shifted : output }

    /// The small grey character above the label: the shifted letter, or once shifted the numbers page's character.
    /// None when it would repeat the label.
    public func hint(shifted isShifted: Bool) -> String? {
        guard let symbol else { return nil }
        let hint = isShifted ? symbol : shifted
        return hint == text(shifted: isShifted) ? nil : hint
    }
}

/// Which system's keyboard the iPhone pages copy. iOS 27 moved the keys and changed a few characters, and a
/// simulator or phone on an older system still draws the old keyboard, so the running system picks it.
public enum OSGeneration: Equatable, Sendable {
    case ios26, ios27

    /// The tests and tools run on a Mac, where they get iOS 26 unless they ask for another.
    public static let current: OSGeneration = {
        #if os(iOS)
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? .ios27 : .ios26
        #else
        .ios26
        #endif
    }()
}

/// The typing keyboard's state: whether the numbers page is up, and shift. It only exists so the keyboard still types
/// without Full Access (App Review 4.4.1). The letters are Thai only; English comes from dictation or the system's
/// own keyboard through the globe.
public struct Typing: Equatable, Sendable {
    public enum Page: Sendable { case letters, numbers }

    public let board: Board
    /// Only the iPhone pages follow it; the iPad's are iPadOS 26's.
    public let generation: OSGeneration
    public private(set) var page: Page = .letters
    public private(set) var shifted = false

    public init(board: Board = .phone, generation: OSGeneration = .current) {
        self.board = board
        self.generation = generation
    }

    public var rows: [[CharacterKey]] {
        switch (board, page) {
        case (.phone, .letters): generation == .ios27 ? Self.kedmanee27 : Self.kedmanee
        case (.phone, .numbers): generation == .ios27 ? Self.numbers27 : Self.numbers
        case (.pad, .letters): Self.padKedmanee
        case (.pad, .numbers): Self.padNumbers
        case (.largePad, .letters): Self.largePadKedmanee
        case (.largePad, .numbers): Self.largePadNumbers
        }
    }

    /// The keyboard's height on this page, suggestion strip included.
    public func height(width: CGFloat) -> CGFloat {
        switch board {
        case .phone: KeyMetrics(width: width, generation: generation).height(rows: rows.count + 1)
        case .pad, .largePad: board.height(width: width)
        }
    }

    /// Above the keys: suggestions, or the Full Access banner.
    public func stripHeight(width: CGFloat) -> CGFloat {
        switch board {
        case .phone: KeyLayout.stripHeight(width: width, generation: generation)
        case .pad, .largePad: board.stripHeight(width: width)
        }
    }

    /// Only the letters page reads taps through the language model; the symbols stay geometric.
    public var decodes: Bool { page == .letters }

    /// Caption of the key that flips between letters and the numbers page.
    public var pageLabel: String { page == .letters ? "123" : "กขค" }

    /// On the numbers page shift is the way to the second symbols page, so it reads as such.
    public var shiftLabel: String? {
        guard page == .numbers else { return nil }
        return shifted ? "123" : "#+="
    }

    /// The 13-inch iPad prints a key's shifted character above its own where neither is Thai, as on a Mac's keycap:
    /// only its - % key. Nil on every other key and once shifted.
    public func stacked(_ key: CharacterKey) -> String? {
        func thai(_ s: String) -> Bool { s.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) } }
        guard board == .largePad, page == .letters, !shifted, key.shifted != key.output, !thai(key.output), !thai(key.shifted) else { return nil }
        return key.shifted
    }

    /// Shift on letters lasts one character, like the system keyboard; on the numbers page it stays put.
    public mutating func type(_ key: CharacterKey) -> String {
        let text = key.text(shifted: shifted)
        if page == .letters { shifted = false }
        return text
    }

    /// A flick down types the key's hint, and ends a shift as a tap does.
    public mutating func flick(_ key: CharacterKey) -> String? {
        guard let hint = key.hint(shifted: shifted) else { return nil }
        if page == .letters { shifted = false }
        return hint
    }

    public mutating func toggleShift() { shifted.toggle() }

    public mutating func togglePage() {
        page = page == .letters ? .numbers : .letters
        shifted = false
    }

    /// Splits on scalars because a Thai combining mark after a space joins the space's grapheme cluster.
    private static func row(_ plain: String, _ shifted: String, _ symbols: String? = nil) -> [CharacterKey] {
        func keys(_ s: String) -> [String] { s.unicodeScalars.split(separator: " ").map { String(String.UnicodeScalarView($0)) } }
        let a = keys(plain)
        let b = keys(shifted)
        let c = symbols.map(keys)
        precondition(a.count == b.count && (c == nil || c!.count == a.count), "a row's layers differ in length")
        return a.indices.map { CharacterKey(output: a[$0], shifted: b[$0], symbol: c?[$0]) }
    }

    /// TIS 820-2538 Kedmanee. ฃ/ฅ sit at the end of the home row, as on the iPhone's own Thai keyboard, so no row is
    /// wider than twelve keys.
    static let kedmanee: [[CharacterKey]] = [
        row("ๅ / - ภ ถ ุ ึ ค ต จ ข ช", "+ ๑ ๒ ๓ ๔ ู ฿ ๕ ๖ ๗ ๘ ๙"),
        row("ๆ ไ ำ พ ะ ั ี ร น ย บ ล", "๐ \" ฎ ฑ ธ ํ ๊ ณ ฯ ญ ฐ ,"),
        row("ฟ ห ก ด เ ้ ่ า ส ว ง ฃ", "ฤ ฆ ฏ โ ฌ ็ ๋ ษ ศ ซ . ฅ"),
        row("ผ ป แ อ ิ ื ท ม ใ ฝ", "( ) ฉ ฮ ฺ ์ ? ฒ ฬ ฦ"),
    ]

    /// iOS 27 puts `_` where iOS 26 has `-`, as the iPad does.
    static let kedmanee27: [[CharacterKey]] = [row("ๅ / _ ภ ถ ุ ึ ค ต จ ข ช", "+ ๑ ๒ ๓ ๔ ู ฿ ๕ ๖ ๗ ๘ ๙")] + kedmanee.dropFirst()

    /// The iPad's Kedmanee: `_` where the iPhone has `-`, ฃ/ฅ at the end of the bottom row, and each position's
    /// numbers-page character as its third layer.
    static let padKedmanee: [[CharacterKey]] = [
        row("ๅ / _ ภ ถ ุ ึ ค ต จ ข ช", "+ ๑ ๒ ๓ ๔ ู ฿ ๕ ๖ ๗ ๘ ๙", "+ 1 2 3 4 5 6 7 8 9 0 ="),
        row("ๆ ไ ำ พ ะ ั ี ร น ย บ ล", "๐ \" ฎ ฑ ธ ํ ๊ ณ ฯ ญ ฐ ,", "@ \" # % ^ & ฿ $ € { } ,"),
        row("ฟ ห ก ด เ ้ ่ า ส ว ง", "ฤ ฆ ฏ โ ฌ ็ ๋ ษ ศ ซ .", "§ _ ¥ … ; : * ' [ ] ."),
        row("ผ ป แ อ ิ ื ท ม ใ ฝ ฃ", "( ) ฉ ฮ ฺ ์ ? ฒ ฬ ฦ ฅ", "( ) ~ - \\ | ? • ! < >"),
    ]

    /// The iPad has one numbers page, without shift: each position's third layer.
    static let padNumbers: [[CharacterKey]] = padKedmanee.map { $0.map { CharacterKey(output: $0.symbol!, shifted: $0.symbol!) } }

    /// The 13-inch iPad's Kedmanee, laid like a Mac's: - and % ahead of ๅ, ฃ/ฅ at the end of the second row. Its keys
    /// show no third layer.
    static let largePadKedmanee: [[CharacterKey]] = [
        row("- ๅ / _ ภ ถ ุ ึ ค ต จ ข ช", "% + ๑ ๒ ๓ ๔ ู ฿ ๕ ๖ ๗ ๘ ๙"),
        row("ๆ ไ ำ พ ะ ั ี ร น ย บ ล ฃ", "๐ \" ฎ ฑ ธ ํ ๊ ณ ฯ ญ ฐ , ฅ"),
        row("ฟ ห ก ด เ ้ ่ า ส ว ง", "ฤ ฆ ฏ โ ฌ ็ ๋ ษ ศ ซ ."),
        row("ผ ป แ อ ิ ื ท ม ใ ฝ", "( ) ฉ ฮ ฺ ์ ? ฒ ฬ ฦ"),
    ]

    /// The 13-inch iPad's one numbers page, without shift.
    static let largePadNumbers: [[CharacterKey]] = [
        row("` 1 2 3 4 5 6 7 8 9 0 < >", "` 1 2 3 4 5 6 7 8 9 0 < >"),
        row("[ ] { } # % ^ * + = \\ | ~", "[ ] { } # % ^ * + = \\ | ~"),
        row("- / : ; ( ) ฿ & @ € ¥", "- / : ; ( ) ฿ & @ € ¥"),
        row("… . , ? ! ' \" _ $", "… . , ? ! ' \" _ $"),
    ]

    static let numbers: [[CharacterKey]] = [
        row("1 2 3 4 5 6 7 8 9 0", "[ ] { } # % ^ * + ="),
        row("- / : ; ( ) ฿ & @ \"", "_ \\ | ~ < > $ € £ •"),
        row(". , ? ! '", ". , ? ! '"),
    ]

    /// iOS 27 has ¥ where iOS 26 has £.
    static let numbers27: [[CharacterKey]] = [numbers[0], row("- / : ; ( ) ฿ & @ \"", "_ \\ | ~ < > $ € ¥ •"), numbers[2]]
}
