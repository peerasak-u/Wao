import CoreText
import SwiftUI
import WaoTyping

/// The system keyboard's label faces and sizes, matched to its screenshots by the label boxes and ink that
/// tools/keyboard_parity.py prints.
enum KeyFont {
    /// 123, กขค, #+= and the like; `shift` for the numbers page's shift key.
    static func label(_ text: String, style: LabelStyle = .ios26, shift: Bool = false) -> (font: Font, lift: CGFloat) {
        if text.isThai { return (.custom("Thonburi", size: style.pageThai), -1.5) }
        if text.count > 2 && text.allSatisfy({ !$0.isLetter && !$0.isNumber }) { return (.system(size: 13), 0) }
        return (.system(size: shift ? style.shiftFigures : 18.5), 0)
    }

    /// Shift, delete, return and the mic; smaller on the twelve-column Thai rows.
    static func icon(narrow: Bool, style: LabelStyle = .ios26) -> Font {
        .system(size: narrow ? style.narrowIcon : style.icon, weight: .regular)
    }

    /// The iPad's specials, which keep their full size beside its larger caps.
    static let padIcon = Font.system(size: 23, weight: .regular)

    static func padIcon(_ metrics: PadMetrics) -> Font { .system(size: metrics.icon, weight: .regular) }

    /// 123 and กขค set small in a corner, as the larger iPads set .?123 and abc.
    static func cornerLabel(_ text: String) -> (font: Font, lift: CGFloat) {
        text.isThai ? (.custom("Thonburi", size: 14), -1) : (.system(size: 15), -2.5)
    }
}

/// How an iPhone keyboard sets its character labels where it differs from iOS 26's, which the defaults are. Read off
/// tools/keyboard_parity.py's label boxes against Apple's keyboard on the same system.
struct LabelStyle: Equatable {
    /// The Thai faces' size against Keycaps at 23 pt, and how far below the iOS 26 place their centre sits.
    var thaiScale: CGFloat = 1
    var thaiDrop: CGFloat = 0
    /// Thai-block characters set in the figures' face, as the system sets them.
    var thaiFigures: Set<String> = []
    /// Figures and symbols against 22 pt and how far below the iOS 26 place they sit, and those set larger than
    /// the rest.
    var figures: CGFloat = 1
    var figureDrop: CGFloat = 0
    var figureScale: [String: CGFloat] = [:]
    /// How much lower than the figures' baseline the system sets these.
    var sunk: [String: CGFloat] = [".": 3, ",": 3, ":": 2.8]
    /// กขค on the page key, and 123 on the numbers page's shift key.
    var pageThai: CGFloat = 16
    var shiftFigures: CGFloat = 18.5
    /// Shift, delete, return, emoji and the mic, and shift and delete on the twelve-column Thai rows.
    var icon: CGFloat = 19
    var narrowIcon: CGFloat = 15
    /// The globe drawn at this size, or nil for the system's own globe button.
    var globe: CGFloat?

    static let ios26 = LabelStyle()

    init() {}

    init(_ metrics: KeyMetrics) {
        switch metrics.generation {
        case .ios26:
            self = .ios26
        case .ios27:
            // Measured on an iPhone 18 Pro (402 pt).
            thaiScale = 22.0 / 23
            thaiDrop = 1.3
            thaiFigures = ["฿"]
            figureScale = ["•": 1.65, "#": 1.3]
            sunk["_"] = 3.3
            pageThai = 14.3
            shiftFigures = 15.4
            if metrics.isDuo {
                // Measured on the iPhone Duo, the same folded (466 pt) and unfolded (669 pt): smaller Thai and
                // figures, a larger กขค, and one size for every icon.
                (thaiScale, thaiDrop) = (15.0 / 23, -0.2)
                (figures, figureDrop) = (18.0 / 22, 0.7)
                pageThai = 18.5
                (icon, narrowIcon, globe) = (20, 20, 20)
            }
        }
    }
}

/// The face iOS draws its own Thai caps and popups in. It is Thonburi redrawn for a cap: ไ ใ โ ฬ ำ are shorter, and a
/// vowel or tone mark stands alone instead of on a dotted circle. It has no public name, so it is read from its file;
/// if a later iOS moves it, the caps fall back to Thonburi.
@MainActor
private enum Keycaps {
    static let keys = font(".Keycaps-Keys", size: 23)
    static let popups = font(".Keycaps-Popups", size: 37.5)
    /// Centring the face's line box on the cap puts its baseline this far above where iOS has it.
    static let lift: CGFloat = 0.8
    private static var sized: [CGFloat: Font?] = [:]

    static func keys(scale: CGFloat) -> Font? {
        if scale == 1 { return keys }
        if let font = sized[scale] { return font }
        let font = font(".Keycaps-Keys", size: 23 * scale)
        sized[scale] = font
        return font
    }

    private static let faces: [CTFontDescriptor] = {
        // A simulator keeps the system's files under its runtime root.
        let root = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? ""
        let url = URL(fileURLWithPath: root + "/System/Library/Fonts/CoreUI/Keycaps.ttc") as CFURL
        return CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor] ?? []
    }()

    private static func font(_ name: String, size: CGFloat) -> Font? {
        let face = faces.first { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String == name }
        return face.map { Font(CTFontCreateWithFontDescriptor($0, size, nil)) }
    }
}

/// A character cap's label: Thai in Keycaps, figures and symbols in the system font, as iOS draws them.
struct CapLabel: View {
    let text: String
    /// The iPad's hints are the same faces, smaller and grey.
    var scale: CGFloat = 1
    var color = Color(.label)
    var style = LabelStyle.ios26

    var body: some View {
        let thai = scale * style.thaiScale
        if style.thaiFigures.contains(text) {
            figure
        } else if text.isThai, let font = Keycaps.keys(scale: thai) {
            line(font, lift: Keycaps.lift).offset(y: style.thaiDrop)
        } else if let mark = LoneMark(text, scale: thai) {
            mark.fill(color).offset(y: style.thaiDrop)
        } else if text.isThai {
            line(.custom("Thonburi-Light", size: 24 * thai), lift: -4.5).offset(y: style.thaiDrop)
        } else {
            figure
        }
    }

    private var figure: some View {
        let size = scale * style.figures * (style.figureScale[text] ?? 1)
        return line(size == 1 ? Self.figures : Self.figures(size: 22 * size), lift: -1.2 + (style.sunk[text] ?? 0))
            .offset(y: style.figureDrop)
    }

    private func line(_ font: Font, lift: CGFloat) -> some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(color)
            .offset(y: lift * scale)
    }

    /// Figures and symbols, with the case-sensitive forms that raise dashes and brackets to the figures.
    private static let figures = figures(size: 22)

    private static func figures(size: CGFloat) -> Font {
        let feature: [UIFontDescriptor.FeatureKey: Int] = [.type: kCaseSensitiveLayoutType, .selector: kCaseSensitiveLayoutOnSelector]
        let font = UIFont.systemFont(ofSize: size)
        return Font(UIFont(descriptor: font.fontDescriptor.addingAttributes([.featureSettings: [feature]]), size: size))
    }
}

/// An iPad cap: below the middle the label, and above it in small grey the character a flick down types, as iPadOS
/// draws its Thai keys. A key being flicked shows what the flick types.
struct PadCapLabel: View {
    let text: String
    let hint: String?
    let metrics: PadMetrics.Labels

    var body: some View {
        ZStack {
            CapLabel(text: text, scale: metrics.scale).offset(y: metrics.drop)
            if let hint {
                CapLabel(text: hint, scale: metrics.hintScale, color: Color(.tertiaryLabel)).offset(y: -metrics.hintRise)
            }
        }
    }
}

/// The 13-inch iPad's - % key: the shifted character above the middle, the key's own below.
struct StackedCapLabel: View {
    let text: String
    let above: String
    let metrics: PadMetrics.Labels

    var body: some View {
        ZStack {
            CapLabel(text: above, scale: metrics.stackScale).offset(y: -metrics.stackAbove)
            CapLabel(text: text, scale: metrics.stackScale).offset(y: metrics.stackBelow)
        }
    }
}

/// The enlarged key above a pressed cap.
struct KeyPopup: View {
    let text: String

    var body: some View {
        label
            .foregroundStyle(Color(.label))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGray4), in: RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
    }

    private var label: Text {
        if !text.isThai { return Text(text).font(.system(size: 30)) }
        if let font = Keycaps.popups { return Text(text).font(font) }
        // Thonburi seats a lone mark on a dotted circle, so without Keycaps it sits on a faint อ instead.
        let mark = text.unicodeScalars.first?.properties.generalCategory == .nonspacingMark
        let base = mark ? Text("อ").foregroundColor(Color(.label).opacity(0.6)) : Text("")
        return (base + Text(text)).font(.custom("Thonburi", size: 30))
    }
}


/// Without Keycaps, a vowel or tone mark drawn alone, as the system keyboard draws it. As text, Thonburi seats a lone
/// mark on a dotted circle, and on a consonant it fuses the two into one glyph; so the pair อ + mark is shaped and the
/// outline's pieces that overlap a lone อ are dropped. ำ counts as a mark: it carries a nikhahit.
struct LoneMark: Shape {
    private let outline: Path
    /// The mark's centre as a fraction of the cap's height from its middle, measured on the system keyboard.
    private let drop: CGFloat

    init?(_ text: String, scale: CGFloat = 1) {
        guard let first = text.unicodeScalars.first else { return nil }
        let below: Set<Unicode.Scalar> = ["\u{0E38}", "\u{0E39}", "\u{0E3A}"]
        if first == "\u{0E33}" {
            (outline, drop) = (Self.mark(text, size: 22 * scale), -0.07)
        } else if first.properties.generalCategory == .nonspacingMark {
            // The system keyboard draws lone marks about a third larger than its letters.
            (outline, drop) = (Self.mark(text, size: 32 * scale), below.contains(first) ? 0.116 : -0.196)
        } else {
            return nil
        }
    }

    private static func mark(_ text: String, size: CGFloat) -> Path {
        let font = CTFontCreateWithName("Thonburi-Light" as CFString, size, nil)
        let base = glyphs("อ", font).boundingBoxOfPath.insetBy(dx: 1, dy: 1)
        let kept = glyphs("อ" + text, font).componentsSeparated().filter { !$0.boundingBoxOfPath.intersects(base) }
        var path = Path()
        // CoreText outlines are y-up from the baseline.
        for piece in kept { path.addPath(Path(piece), transform: CGAffineTransform(scaleX: 1, y: -1)) }
        return path
    }

    private static func glyphs(_ text: String, _ font: CTFont) -> CGPath {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                if let outline = CTFontCreatePathForGlyph(font, glyph, nil) {
                    path.addPath(outline, transform: CGAffineTransform(translationX: position.x, y: position.y))
                }
            }
        }
        return path
    }

    func path(in rect: CGRect) -> Path {
        let ink = outline.boundingRect
        return outline.offsetBy(dx: rect.midX - ink.midX, dy: rect.midY + drop * rect.height - ink.midY)
    }
}

extension String {
    var isThai: Bool { unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) } }
}
