import SwiftUI
import WaoCore

enum InkFont {
    static let regular = "Anuphan-Regular"
    static let medium = "Anuphan-Medium"
    static let semibold = "Anuphan-SemiBold"
    static let bold = "Anuphan-Bold"
    static let hand = "Itim-Regular"

    static func name(for weight: Font.Weight) -> String {
        switch weight {
        case .medium: medium
        case .semibold: semibold
        case .bold, .heavy, .black: bold
        default: regular
        }
    }

    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular, fallback: UIFont.Weight = .regular) -> UIFont {
        UIFont(name: name(for: weight), size: size) ?? .systemFont(ofSize: size, weight: fallback)
    }
}

/// One ไม้เอก at rest; live, it multiplies into a waveform, the newest level in the centre spreading outwards;
/// shimmering, every stroke stays low. The caller feeds `perSide + 1` levels, newest last.
struct MaiEkWave: View {
    enum Look { case breathing, live, shimmer }

    static let perSide = 3

    let levels: [Float]
    let look: Look

    var body: some View {
        HStack(spacing: 4) {
            ForEach(-Self.perSide...Self.perSide, id: \.self) { i in
                let hidden = look == .breathing && i != 0
                Image(decorative: "MaiEk")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: hidden ? 0 : height(abs(i)))
                    .opacity(hidden ? 0 : 1)
            }
        }
        .animation(.easeOut(duration: 0.08), value: levels)
        .animation(.snappy, value: look)
    }

    private func height(_ age: Int) -> CGFloat {
        let level = CGFloat(levels[levels.count - 1 - age])
        switch look {
        case .breathing: return 56
        case .shimmer: return 12 + level * 12
        case .live:
            let falloff = 1 - CGFloat(age) / CGFloat(Self.perSide + 1)
            return 12 + level * 40 * falloff * falloff
        }
    }
}

/// The preview from the top of its box; once it runs past three lines its start is clipped off the top, so the
/// words being spoken stay in view.
struct HeardText: View {
    static let size: CGFloat = 21
    private static let font = UIFont(name: InkFont.medium, size: size) ?? .systemFont(ofSize: size, weight: .medium)
    static let lineHeight = font.lineHeight

    let heard: Heard
    let settled: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Text((heard.clipped ? "…" : "") + heard.text)
                .font(Font(Self.font as CTFont))
                .foregroundStyle(Color(.label).opacity(settled ? 0.4 : 1))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: Self.lineHeight * 3, alignment: .bottom)
                // Without this the cap takes the whole offered height and short text sinks to the bottom.
                .fixedSize(horizontal: false, vertical: true)
                .clipped()
                .frame(maxHeight: .infinity, alignment: .top)
            if settled { ProgressView() }
        }
    }
}
