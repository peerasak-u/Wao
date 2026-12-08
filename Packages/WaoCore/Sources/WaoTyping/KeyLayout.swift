import CoreGraphics

/// A key placed on the typing grid.
public struct PlacedKey: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case character(CharacterKey)
        case shift
        case delete
        case enter
        /// The 13-inch iPads' tab, abc (the next keyboard) and, where their numbers page has undo, our emoji.
        case tab
        case nextKeyboard
        case emoji
    }

    public let id: String
    public let kind: Kind
    /// Where a touch lands on this key: the cap plus its share of the gaps, out to the screen edge on the outer keys.
    public let hit: CGRect
    public let cap: CGRect

    public var slot: KeySlot { KeySlot(hit: hit, cap: cap) }

    /// The middle `fraction` of the cap in each direction: a touch here types this key whatever the context says.
    public func anchor(_ fraction: CGFloat) -> CGRect {
        cap.insetBy(dx: cap.width * (1 - fraction) / 2, dy: cap.height * (1 - fraction) / 2)
    }
}

public enum HorizontalSide: Sendable { case leading, trailing }

/// A bottom-row key: no character, so only where it is drawn and where it takes touches.
public struct KeySlot: Equatable, Sendable {
    public let hit: CGRect
    public let cap: CGRect
}

/// The iPhone system keyboard's measurements (portrait), read off screenshots with tools/keyboard_parity.py, for the
/// system whose keyboard the pages copy.
public struct KeyMetrics: Equatable, Sendable {
    /// Screen edge to the outermost caps.
    public let margin: CGFloat
    /// Height of the band the rows share, bottom row included, whatever the number of rows.
    public let rowsHeight: CGFloat
    /// Between two caps in a row and between two rows, on the four-row numbers and symbols pages; the five-row Thai
    /// pages keep 6 for both.
    private let wideGap: CGFloat
    private let wideRowGap: CGFloat
    /// The bottom row is laid in this many columns, margin to margin, each the width of a cap and a gap.
    public let bottomColumns: CGFloat
    /// Top of the keyboard to the top of the first row's caps; the suggestion strip lives above.
    public let firstCapTop: CGFloat
    /// Below the lowest caps, inside our view.
    public let bottom: CGFloat
    /// The iPhone Duo's keyboard, which sets its labels and icons a size of its own in both poses.
    public let isDuo: Bool
    /// iOS 27 fits the keyboard to each page: the bottom row stays put and a page with fewer rows is shorter by the
    /// rows' wider gaps. iOS 26 keeps the five-row page's height for every page.
    public let fitsPage: Bool
    /// Which system's keyboard these copy; its labels follow it too.
    public let generation: OSGeneration

    /// iOS 26 measured at 390 pt (iPhone 16e) and 440 pt (iPhone 17 Pro Max); a Pro Max class width gets the second.
    /// iOS 27 measured at 402 pt (iPhone 18 Pro), 466 pt (iPhone Duo, folded) and 669 pt (iPhone Duo, unfolded).
    public init(width: CGFloat, generation: OSGeneration = .current) {
        self.generation = generation
        switch (generation, width) {
        case (.ios26, _):
            (margin, rowsHeight) = width >= 428 ? (20.0 / 3, 224) : (26.0 / 3, 216)
            (firstCapTop, bottom, fitsPage, isDuo) = (35, 0, false, false)
            (wideGap, wideRowGap, bottomColumns) = (6, 11, 10)
        case (.ios27, ..<460):
            // Apple's caps start 51 pt below the panel's top and ours 51.67: iOS 27 draws 16.67 pt of panel above
            // a third-party keyboard's view on an iPhone, and clips the view 4 pt above where Apple's bottom row
            // ends, which leaves every cap 4 pt higher than Apple's.
            (margin, rowsHeight) = (20.0 / 3, width >= 428 ? 224 : 216)
            (firstCapTop, bottom, fitsPage, isDuo) = (103.0 / 3, 0, true, false)
            (wideGap, wideRowGap, bottomColumns) = (6, 11, 10)
        case (.ios27, ..<600):
            // The folded Duo: 11 pt of panel above our view, and Apple's bottom row ends 7 pt above its bottom.
            (margin, rowsHeight) = (20.0 / 3, 224)
            (firstCapTop, bottom, fitsPage, isDuo) = (40, 7, true, true)
            (wideGap, wideRowGap, bottomColumns) = (6, 11, 10)
        case (.ios27, _):
            // The unfolded Duo: wider margins, rows only a little taller than the phone's, the numbers pages spaced
            // wider, the bottom row's keys narrower than a tenth of the width, and 3 pt below the bottom row.
            (margin, rowsHeight) = (18, 239.17)
            (firstCapTop, bottom, fitsPage, isDuo) = (40, 3, true, true)
            (wideGap, wideRowGap, bottomColumns) = (9, 14, 10.7)
        }
    }

    /// Gap between two rows of caps: tighter when the Thai page fits five rows into the same band.
    public func rowGap(rows: Int) -> CGFloat { rows >= 5 ? 6 : wideRowGap }

    /// Between two caps in a row, on a page of `rows` rows, bottom row included.
    public func gap(rows: Int) -> CGFloat { rows >= 5 ? 6 : wideGap }

    /// A cap plus the gap after it, when `columns` caps fill the width between the margins.
    public func pitch(columns: CGFloat, width: CGFloat, rows: Int = 5) -> CGFloat {
        (width - 2 * margin + gap(rows: rows)) / columns
    }

    /// Which keys flank the space bar, and how wide the leading ones and return are, in bottom-row columns. iOS 26
    /// gives 123 and emoji two and a half columns between them and return the last two and a half, the globe and
    /// voice keys taking the leading keys' width out of the space bar. iOS 27, when the globe is in the row (the
    /// iPhone Duo), sets 123, globe and emoji a column each and keeps a column for dictation before a
    /// column-and-a-half return; without our voice key the space bar takes that column.
    public func bottomRecipe(globe: Bool, voice: Bool) -> BottomRecipe {
        if generation == .ios27, globe {
            return BottomRecipe(leading: [.page, .globe, .emoji], trailing: voice ? [.voice] : [], leadingColumns: 1, returnColumns: 1.5)
        }
        return BottomRecipe(leading: [.page, .emoji] + (globe ? [.globe] : []) + (voice ? [.voice] : []), trailing: [],
                            leadingColumns: 1.25, returnColumns: 2.5)
    }

    /// The keyboard's height, suggestion strip included, on the five-row page.
    public var height: CGFloat { height(rows: 5) }

    /// The keyboard's height on a page of `rows` rows, bottom row included: down to its lowest caps and the band
    /// below them.
    public func height(rows: Int) -> CGFloat { firstCapTop + rowsHeight - rowGap(rows: fitsPage ? rows : 5) + bottom }
}

/// A bottom-row key other than space and return.
public enum BottomKey: Equatable, Sendable {
    case page, emoji, globe, voice
}

/// The keys either side of the space bar, outermost first on the left and innermost first on the right, and the
/// columns each leading key and the return key take up, gap included.
public struct BottomRecipe: Equatable, Sendable {
    public let leading: [BottomKey]
    public let trailing: [BottomKey]
    public let leadingColumns: CGFloat
    public let returnColumns: CGFloat
}

/// The bottom row laid out: each key with where it is drawn and takes touches.
public struct BottomRow: Equatable, Sendable {
    public struct Placed: Equatable, Sendable {
        public let key: BottomKey
        public let slot: KeySlot
    }

    public let leading: [Placed]
    public let space: KeySlot
    public let trailing: [Placed]
    public let enter: KeySlot
}

/// Which of Apple's Thai keyboards the typing pages copy: each page's characters (`Typing`), how its rows are laid and
/// its measurements. The keyboard's controller picks it from the device and the width it is given.
public enum Board: Equatable, Sendable {
    case phone
    /// The iPad's Thai keyboard: twelve keys a row and a grey third layer on each key.
    case pad
    /// The 13-inch iPads' fuller, Mac-like Thai keyboard: tab, abc, ฃ at the end of the second row and - % ahead of ๅ.
    case largePad

    /// iPadOS picks its keyboard by the device, not the width: a 13-inch iPad (1024 or 1032 pt across in portrait) has
    /// the fuller one in both orientations, while an 11-inch turned to landscape (1180 or 1210 pt) keeps the standard
    /// one. A keyboard no wider than a phone (floating, or in a compact window) is the phone's, as Apple's is there.
    public init(pad: Bool, screen: CGSize, width: CGFloat) {
        if !pad || width <= Self.phoneWidth {
            self = .phone
        } else {
            self = min(screen.width, screen.height) >= 1000 ? .largePad : .pad
        }
    }

    /// Wider than any phone keyboard, narrower than any iPad's full-width one.
    static let phoneWidth: CGFloat = 500

    public func padMetrics(width: CGFloat) -> PadMetrics? {
        switch self {
        case .phone: nil
        case .pad: PadMetrics(width: width)
        case .largePad: PadMetrics(largeWidth: width)
        }
    }

    public func stripHeight(width: CGFloat) -> CGFloat {
        padMetrics(width: width)?.strip ?? KeyLayout.stripHeight(width: width)
    }

    public func height(width: CGFloat) -> CGFloat {
        padMetrics(width: width)?.height ?? KeyMetrics(width: width).height
    }

    /// The iPad's keys darken under the finger and show no enlarged key above it.
    public var popups: Bool { self == .phone }

    /// How the iPad rows are laid. The standard one: delete ends the top row, the second row is a quarter key in and
    /// ends short, return ends the third, and the fourth sits centred between two shift keys, or alone on the numbers
    /// page. The 13-inch: delete ends the top row, tab leads the second to the right margin, the third sits centred
    /// between abc and return, the fourth between two shift keys; its numbers page has undo where abc was (our emoji)
    /// and its fourth row starts one key late with redo and no right-hand key, which we leave empty.
    func recipes(_ page: Typing.Page) -> [RowRecipe] {
        switch self {
        case .largePad:
            [RowRecipe(start: .indent(0), end: .delete),
             RowRecipe(start: .flush(.tab), end: nil),
             RowRecipe(start: .centred(page == .letters ? .nextKeyboard : .emoji), end: .enter),
             page == .letters ? RowRecipe(start: .centred(.shift), end: nil) : RowRecipe(start: .skipping(1), end: nil)]
        default:
            [RowRecipe(start: .indent(0), end: .delete),
             RowRecipe(start: .indent(0.25), end: nil),
             RowRecipe(start: .indent(0.5), end: .enter),
             RowRecipe(start: .centred(page == .letters ? .shift : nil), end: nil)]
        }
    }
}

/// Where a row of iPad keys starts and what closes it. A special key at the end, or either side of a centred row,
/// takes the room left to the margin.
struct RowRecipe: Equatable, Sendable {
    enum Start: Equatable, Sendable {
        /// The characters start this many key pitches in from the margin.
        case indent(CGFloat)
        /// The characters sit centred on the screen; the key, if any, fills each side.
        case centred(PlacedKey.Kind?)
        /// The characters end at the right margin; the key fills the room to the left one.
        case flush(PlacedKey.Kind)
        /// Centred as though this many more keys led the row, their places left empty.
        case skipping(Int)
    }

    let start: Start
    let end: PlacedKey.Kind?
}

/// The iPad system keyboard's measurements (iPadOS 26.5, Thai), read off screenshots with tools/keyboard_parity.py.
/// The key pitch follows from the width and the top row, margin to margin: on the standard keyboard twelve keys and a
/// delete a quarter key wider, on the 13-inch thirteen keys and a delete 1.6 caps wide.
public struct PadMetrics: Equatable, Sendable {
    public let margin: CGFloat
    public let gap: CGFloat
    public let capHeight: CGFloat
    /// Top of one row's caps to the next.
    public let rowPitch: CGFloat
    /// Below the lowest caps, inside our view: iPadOS keeps the home indicator's band under a third-party keyboard.
    public let bottom: CGFloat
    /// The bottom row's keys left of the space bar, outermost first, and right of it, innermost first. The numbers
    /// page has undo and redo where the letters have ABC; we have neither, so its two keys keep their own widths.
    public let leading: [CGFloat]
    public let trailingLetters: [CGFloat]
    public let trailingNumbers: [CGFloat]
    /// The 11-inch and larger set special keys' labels small in the cap's outer lower corner; the mini centres them.
    public let cornerLabels: Bool
    /// How far in from the cap's side and bottom a corner label's box sits.
    public let corner: CGSize
    /// The point size of the special keys' symbols.
    public let icon: CGFloat
    public let labels: Labels
    /// The top row in pitches, and in gaps less: the pitch is (width - 2 margins + `spanGaps` gaps) / `span`.
    let span: CGFloat
    let spanGaps: CGFloat

    /// A character cap's label and hint against the iPhone's: their size, and how far their centres sit below and
    /// above the cap's.
    public struct Labels: Equatable, Sendable {
        public let scale: CGFloat
        public let drop: CGFloat
        public let hintScale: CGFloat
        public let hintRise: CGFloat
        /// The 13-inch's - % key shows its shifted % above its -, both smaller than a letter: their size, and how far
        /// above and below the cap's centre each label's centre sits.
        public var stackScale: CGFloat = 1
        public var stackAbove: CGFloat = 0
        public var stackBelow: CGFloat = 0
    }
    /// The suggestion strip, ours: iPadOS draws its own shortcut bar above the keyboard's view.
    public let strip: CGFloat = 36

    /// Measured on the iPad mini (744 pt), the 11-inch iPad Pro (834 pt) and the 11-inch in landscape (1210 pt);
    /// other widths take the nearest.
    public init(width: CGFloat) {
        switch width {
        case ..<790:
            (margin, gap, capHeight, rowPitch, bottom) = (6, 12, 42.5, 51.625, 8)
            (leading, trailingLetters, trailingNumbers, cornerLabels) = ([50, 57, 57], [50, 50, 50], [50, 50], false)
            labels = Labels(scale: 0.965, drop: 9.25, hintScale: 0.6, hintRise: 10.25)
        case ..<1100:
            (margin, gap, capHeight, rowPitch, bottom) = (9, 10, 42.5, 51.625, 8)
            (leading, trailingLetters, trailingNumbers, cornerLabels) = ([65, 64.5, 64], [64.33, 64.33, 64.33], [79.5, 79], true)
            labels = Labels(scale: 0.965, drop: 9.25, hintScale: 0.6, hintRise: 10.25)
        default:
            (margin, gap, capHeight, rowPitch, bottom) = (15, 14, 56.5, 68.625, 11)
            (leading, trailingLetters, trailingNumbers, cornerLabels) = ([89.5, 87.5, 87.5], [87.5, 88, 87.5], [108.5, 108.5], true)
            labels = Labels(scale: 1.144, drop: 11, hintScale: 0.79, hintRise: 13)
        }
        (corner, icon, span, spanGaps) = (CGSize(width: 7, height: 5), 23, 13.25, 1)
    }

    /// The 13-inch iPad's keyboard, measured at 1032 pt (portrait) and 1376 pt (landscape).
    public init(largeWidth width: CGFloat) {
        if width < 1200 {
            (margin, gap, capHeight, rowPitch, bottom) = (3.5, 7, 58, 65, 4)
            (leading, trailingLetters, cornerLabels) = ([89, 89, 89], [138, 137.5], true)
            (corner, icon) = (CGSize(width: 11, height: 10), 20)
            labels = Labels(scale: 1, drop: 1.3, hintScale: 1, hintRise: 0, stackScale: 0.78, stackAbove: 11.3, stackBelow: 16.7)
        } else {
            (margin, gap, capHeight, rowPitch, bottom) = (5, 10, 75, 84, 4)
            (leading, trailingLetters, cornerLabels) = ([117.5, 118, 117.5], [182, 182.5], true)
            (corner, icon) = (CGSize(width: 14, height: 10), 24)
            labels = Labels(scale: 1.25, drop: 1.4, hintScale: 1.25, hintRise: 0, stackScale: 1, stackAbove: 14.7, stackBelow: 21.7)
        }
        trailingNumbers = trailingLetters
        (span, spanGaps) = (14.6, 1.6)
    }

    /// A cap plus the gap after it.
    public func pitch(width: CGFloat) -> CGFloat { (width - 2 * margin + spanGaps * gap) / span }

    /// Strip, then a row gap, four rows of characters, the bottom row and the band under it.
    public var height: CGFloat { strip + rowPitch - capHeight + 4 * rowPitch + capHeight + bottom }
}

/// Keys are laid out by hand rather than in stacks so the popup and the hit areas know each key's exact frame.
/// It lives here, not in the keyboard, so the tap decoder, its eval and the tests measure the geometry that ships.
/// Coordinates start at the top of the key area, below the suggestion strip.
public struct KeyLayout: Equatable, Sendable {
    /// Above the key area: suggestions, or the Full Access banner.
    public static func stripHeight(width: CGFloat, generation: OSGeneration = .current) -> CGFloat {
        let metrics = KeyMetrics(width: width, generation: generation)
        return metrics.firstCapTop - metrics.rowGap(rows: 5) / 2
    }

    private enum Geometry: Equatable, Sendable {
        case phone(KeyMetrics, rows: Int)
        case pad(Board, PadMetrics, Typing.Page)
    }

    public let size: CGSize
    public let keys: [PlacedKey]
    private let geometry: Geometry
    /// Screen edge to the edge of our view.
    private let inset: CGFloat
    private let bottomCap: CGRect
    private let bottomHitTop: CGFloat

    public var board: Board {
        if case .pad(let board, _, _) = geometry { board } else { .phone }
    }

    public var phoneMetrics: KeyMetrics? {
        if case .phone(let metrics, _) = geometry { metrics } else { nil }
    }

    public var padMetrics: PadMetrics? {
        if case .pad(_, let metrics, _) = geometry { metrics } else { nil }
    }

    /// Which side of the keyboard a special key's label hugs, on the iPads that set them in a corner.
    public func corner(of slot: KeySlot) -> HorizontalSide? {
        guard case .pad(_, let metrics, _) = geometry, metrics.cornerLabels else { return nil }
        return slot.cap.midX < size.width / 2 ? .leading : .trailing
    }

    public init(width: CGFloat, screenWidth: CGFloat? = nil, typing: Typing) {
        if typing.board == .phone {
            self.init(width: width, screenWidth: screenWidth, rows: typing.rows, generation: typing.generation)
        } else {
            self.init(padWidth: width, screenWidth: screenWidth, board: typing.board, page: typing.page, rows: typing.rows)
        }
    }

    private init(padWidth viewWidth: CGFloat, screenWidth: CGFloat?, board: Board, page: Typing.Page, rows: [[CharacterKey]]) {
        let screen = max(screenWidth ?? viewWidth, viewWidth)
        let metrics = board.padMetrics(width: screen)!
        let recipes = board.recipes(page)
        let m = metrics.margin, g = metrics.gap, h = metrics.capHeight
        let pitch = metrics.pitch(width: screen), capWidth = pitch - g
        let inset = (screen - viewWidth) / 2
        func capTop(_ r: Int) -> CGFloat { metrics.rowPitch - h + CGFloat(r) * metrics.rowPitch }
        func hitTop(_ r: Int) -> CGFloat { r == 0 ? 0 : (capTop(r - 1) + h + capTop(r)) / 2 }
        func span(_ r: Int, from x0: CGFloat, to x1: CGFloat) -> CGRect { CGRect(x: x0, y: capTop(r), width: x1 - x0, height: h) }

        var placed: [PlacedKey] = []
        for (r, (row, recipe)) in zip(rows, recipes).enumerated() {
            let run = CGFloat(row.count) * pitch - g
            var lead: PlacedKey.Kind?
            var end = recipe.end
            let x0: CGFloat
            switch recipe.start {
            case .indent(let pitches):
                x0 = m + pitches * pitch
            case .centred(let kind):
                x0 = (screen - run) / 2
                lead = kind
                end = end ?? kind
            case .flush(let kind):
                x0 = screen - m - run
                lead = kind
            case .skipping(let slots):
                x0 = (screen - run - CGFloat(slots) * pitch) / 2 + CGFloat(slots) * pitch
            }
            var caps = row.indices.map { span(r, from: x0 + CGFloat($0) * pitch, to: x0 + CGFloat($0) * pitch + capWidth) }
            var kinds: [(String, PlacedKey.Kind)] = row.enumerated().map { ("\(r).\($0.offset)", .character($0.element)) }
            if let lead {
                caps.insert(span(r, from: m, to: x0 - g), at: 0)
                kinds.insert(("\(r).lead", lead), at: 0)
            }
            if let end {
                caps.append(span(r, from: x0 + run + g, to: screen - m))
                kinds.append(("\(r).end", end))
            }
            let hits = Self.hits(caps, inset: inset, width: viewWidth, top: hitTop(r), bottom: hitTop(r + 1))
            placed += zip(kinds, zip(hits, caps)).map { PlacedKey(id: $0.0, kind: $0.1, hit: $1.0, cap: $1.1.offsetBy(dx: -inset, dy: 0)) }
        }
        keys = placed
        geometry = .pad(board, metrics, page)
        self.inset = inset
        size = CGSize(width: viewWidth, height: capTop(rows.count) + h + metrics.bottom)
        bottomCap = CGRect(x: m, y: capTop(rows.count), width: screen - 2 * m, height: h)
        bottomHitTop = hitTop(rows.count)
    }

    /// `rows` are the character rows. Shift and delete flank the last one, and the bottom row (page, language, space,
    /// return) comes from `bottomRow(leading:)`. iOS 26 gives a third-party keyboard a view narrower than the screen,
    /// centred on it, while the system keyboard spreads its caps over the whole `screenWidth`; the caps go where the
    /// system draws them and the hit areas stop at the edges of our `width`.
    public init(width: CGFloat, screenWidth: CGFloat? = nil, rows: [[CharacterKey]], generation: OSGeneration = .current) {
        let screen = max(screenWidth ?? width, width)
        let metrics = KeyMetrics(width: screen, generation: generation)
        let strip = Self.stripHeight(width: screen, generation: generation)
        geometry = .phone(metrics, rows: rows.count + 1)
        size = CGSize(width: width, height: metrics.height(rows: rows.count + 1) - strip)
        let inset = (screen - width) / 2, viewWidth = width
        self.inset = inset
        let width = screen
        let m = metrics.margin, g = metrics.gap(rows: rows.count + 1)
        let last = rows.count - 1
        let columns = max(rows.map(\.count).max() ?? 10, (rows.last?.count ?? 0) + 2, 10)
        let pitch = metrics.pitch(columns: CGFloat(columns), width: width, rows: rows.count + 1)
        let capWidth = pitch - g
        let rowPitch = metrics.rowsHeight / CGFloat(rows.count + 1)
        let capHeight = rowPitch - metrics.rowGap(rows: rows.count + 1)
        func capTop(_ r: Int) -> CGFloat { metrics.firstCapTop - strip + CGFloat(r) * rowPitch }
        /// Halfway between one row's caps and the next, the edge of the view above the first.
        func hitTop(_ r: Int) -> CGFloat { r == 0 ? 0 : (capTop(r - 1) + capHeight + capTop(r)) / 2 }

        var placed: [PlacedKey] = []
        for (r, row) in rows.enumerated() {
            var caps: [CGRect]
            if r == last, row.count + 2 == columns {
                caps = (0..<columns).map { CGRect(x: m + CGFloat($0) * pitch, y: capTop(r), width: capWidth, height: capHeight) }
            } else if r == last {
                // Letters share the span between one and a half columns in from each side; shift and delete take the rest.
                let span = width - 2 * (m + 1.5 * pitch)
                let w = (span - CGFloat(row.count - 1) * g) / CGFloat(row.count)
                let special = capWidth * 1.345
                caps = [CGRect(x: m, y: capTop(r), width: special, height: capHeight)]
                caps += row.indices.map { CGRect(x: m + 1.5 * pitch + CGFloat($0) * (w + g), y: capTop(r), width: w, height: capHeight) }
                caps.append(CGRect(x: width - m - special, y: capTop(r), width: special, height: capHeight))
            } else {
                let indent = CGFloat(columns - row.count) / 2 * pitch
                caps = row.indices.map { CGRect(x: m + indent + CGFloat($0) * pitch, y: capTop(r), width: capWidth, height: capHeight) }
            }
            let top = hitTop(r), bottom = hitTop(r + 1)
            let hits = Self.hits(caps, inset: inset, width: viewWidth, top: top, bottom: bottom)
            caps = caps.map { $0.offsetBy(dx: -inset, dy: 0) }
            var kinds: [(String, PlacedKey.Kind)] = row.enumerated().map { ("\(r).\($0.offset)", .character($0.element)) }
            if r == last { kinds = [("shift", .shift)] + kinds + [("delete", .delete)] }
            placed += zip(kinds, zip(hits, caps)).map { PlacedKey(id: $0.0, kind: $0.1, hit: $1.0, cap: $1.1) }
        }
        keys = placed
        bottomCap = CGRect(x: m, y: capTop(rows.count), width: width - 2 * m, height: capHeight)
        bottomHitTop = hitTop(rows.count)
    }

    /// Each cap's hit area runs to the middle of the gaps beside it, and the outer ones to the edges of our view,
    /// `width` wide and `inset` in from the screen's edge. Takes screen coordinates, returns view coordinates.
    private static func hits(_ caps: [CGRect], inset: CGFloat, width: CGFloat, top: CGFloat, bottom: CGFloat) -> [CGRect] {
        caps.indices.map { i in
            let left = i == 0 ? 0 : (caps[i - 1].maxX + caps[i].minX) / 2 - inset
            let right = i == caps.count - 1 ? width : (caps[i].maxX + caps[i + 1].minX) / 2 - inset
            return CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
    }

    /// The bottom row, from `metrics.bottomRecipe`: the leading keys from the left margin, return at the right margin
    /// with the trailing keys a column each before it, and the space bar between them. On iOS 26 that lines space and
    /// return up with the second row's third and eighth keys.
    public func bottomRow(globe: Bool = false, voice: Bool = false) -> BottomRow {
        guard case .phone(let metrics, let rows) = geometry else { preconditionFailure("the iPad's bottom row is padBottomRow") }
        let recipe = metrics.bottomRecipe(globe: globe, voice: voice)
        let screen = size.width + 2 * inset
        let m = metrics.margin, g = metrics.gap(rows: rows), y = bottomCap.minY, h = bottomCap.height
        let pitch = metrics.pitch(columns: metrics.bottomColumns, width: screen, rows: rows)
        let returnX = m + (metrics.bottomColumns - recipe.returnColumns) * pitch
        let small = (m + 2 * recipe.leadingColumns * pitch - g - m - g) / 2
        let lead = recipe.leading.count, trail = recipe.trailing.count
        var caps = (0..<lead).map { CGRect(x: m + CGFloat($0) * (small + g), y: y, width: small, height: h) }
        let spaceX = m + CGFloat(lead) * (small + g)
        let trailX = returnX - CGFloat(trail) * pitch
        caps.append(CGRect(x: spaceX, y: y, width: trailX - g - spaceX, height: h))
        caps += (0..<trail).map { CGRect(x: trailX + CGFloat($0) * pitch, y: y, width: pitch - g, height: h) }
        caps.append(CGRect(x: returnX, y: y, width: screen - m - returnX, height: h))
        let hits = Self.hits(caps, inset: inset, width: size.width, top: bottomHitTop, bottom: size.height)
        let slots = zip(hits, caps.map { $0.offsetBy(dx: -inset, dy: 0) }).map(KeySlot.init)
        return BottomRow(leading: zip(recipe.leading, slots).map(BottomRow.Placed.init),
                         space: slots[lead],
                         trailing: zip(recipe.trailing, slots.dropFirst(lead + 1)).map(BottomRow.Placed.init),
                         enter: slots[lead + trail + 1])
    }

    /// The iPad's bottom row: `leading` keys at the measured widths from the left margin, the page's own keys right
    /// of the space bar out to the right margin, and the space bar between them.
    public func padBottomRow(leading: Int) -> (leading: [KeySlot], space: KeySlot, trailing: [KeySlot]) {
        guard case .pad(_, let metrics, let page) = geometry else { preconditionFailure("the iPhone's bottom row is bottomRow") }
        let rightWidths = page == .letters ? metrics.trailingLetters : metrics.trailingNumbers
        let trailing = rightWidths.count
        let screen = size.width + 2 * inset
        let g = metrics.gap, y = bottomCap.minY, h = bottomCap.height
        func caps(_ widths: [CGFloat], from x: CGFloat) -> [CGRect] {
            var x = x
            return widths.map { w in
                defer { x += w + g }
                return CGRect(x: x, y: y, width: w, height: h)
            }
        }
        let left = caps(Array(metrics.leading.prefix(leading)), from: bottomCap.minX)
        let right = caps(rightWidths, from: screen - metrics.margin - rightWidths.reduce(0, +) - CGFloat(trailing - 1) * g)
        let spaceX = left.last.map { $0.maxX + g } ?? bottomCap.minX
        let spaceEnd = right.first.map { $0.minX - g } ?? bottomCap.maxX
        let all = left + [CGRect(x: spaceX, y: y, width: spaceEnd - spaceX, height: h)] + right
        let hits = Self.hits(all, inset: inset, width: size.width, top: bottomHitTop, bottom: size.height)
        let slots = zip(hits, all.map { $0.offsetBy(dx: -inset, dy: 0) }).map(KeySlot.init)
        return (Array(slots.prefix(leading)), slots[leading], Array(slots.suffix(trailing)))
    }

    /// The rows of character keys, shift and delete included: everything above the bottom row.
    public var characterArea: CGRect { CGRect(x: 0, y: 0, width: size.width, height: bottomHitTop) }

    public var characterKeys: [PlacedKey] {
        keys.filter { if case .character = $0.kind { true } else { false } }
    }

    /// The key whose fixed hit rect holds `point`, shift and delete included.
    public func key(at point: CGPoint) -> PlacedKey? {
        keys.first { $0.hit.contains(point) }
    }
}
