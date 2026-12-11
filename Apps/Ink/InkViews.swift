import SwiftUI

extension View {
    func screenBackground() -> some View {
        font(.ink(16))
            .foregroundStyle(Palette.ink)
            .background {
                ZStack {
                    Palette.canvas
                    DotGrid()
                        .mask(LinearGradient(stops: [
                            .init(color: .black, location: 0),
                            .init(color: .clear, location: 0.55),
                        ], startPoint: .top, endPoint: .bottom))
                }
                .ignoresSafeArea()
            }
    }

    func card(lit: Bool = false) -> some View {
        background(Palette.canvas, in: InkShape.card)
            .overlay(InkShape.card.strokeBorder(Palette.ink, lineWidth: lit ? 2 : 1.5))
    }

    func pill(prominent: Bool) -> some View {
        foregroundStyle(prominent ? Palette.canvas : Palette.ink)
            .background {
                if prominent {
                    Capsule().fill(Palette.ink)
                } else {
                    Capsule().fill(Palette.canvas)
                        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                }
            }
    }
}

enum InkShape {
    /// Slightly unequal corners, so a box reads as drawn by hand.
    static let card = UnevenRoundedRectangle(
        topLeadingRadius: 20, bottomLeadingRadius: 16, bottomTrailingRadius: 21, topTrailingRadius: 17,
        style: .continuous
    )
}

struct DotGrid: View {
    private static let diameter: CGFloat = 1.8
    private static let spacing: CGFloat = 18

    var color = Palette.dot

    var body: some View {
        Canvas { context, size in
            var dots = Path()
            for y in stride(from: Self.spacing / 2, to: size.height, by: Self.spacing) {
                for x in stride(from: Self.spacing / 2, to: size.width, by: Self.spacing) {
                    dots.addEllipse(in: CGRect(x: x - Self.diameter / 2, y: y - Self.diameter / 2, width: Self.diameter, height: Self.diameter))
                }
            }
            context.fill(dots, with: .color(color))
        }
    }
}

struct PillButton: View {
    let title: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.ink(14, prominent ? .semibold : .medium))
                .padding(.horizontal, prominent ? 18 : 14)
                .frame(minHeight: 32)
                .pill(prominent: prominent)
        }
        .buttonStyle(Pressable())
    }
}

struct Pressable: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct InkSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Palette.ink : Palette.canvas)
                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                .frame(width: 46, height: 27)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? Palette.canvas : Palette.ink)
                        .padding(5)
                }
                .animation(.snappy(duration: 0.2), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct StrokeProgress: View {
    private static let count = 16

    let value: Double

    var body: some View {
        let filled = Int(value * Double(Self.count))
        HStack(spacing: 6) {
            ForEach(0..<Self.count, id: \.self) { i in
                Image(decorative: "MaiEk")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 20)
                    .foregroundStyle(i < filled ? Palette.ink : Palette.hairline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut, value: filled)
    }
}

/// One ไม้เอก at rest; live, it multiplies into a waveform, the newest level in the centre spreading outwards;
/// shimmering, every stroke stays low. The caller feeds `perSide + 1` levels, newest last. `size` is the height at
/// rest; every other height and the gaps scale with it.
struct MaiEkWave: View {
    enum Look { case breathing, live, shimmer }

    static let perSide = 3

    let levels: [Float]
    let look: Look
    var size: CGFloat = 56

    var body: some View {
        HStack(spacing: 4 * scale) {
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

    private var scale: CGFloat { size / 56 }

    private func height(_ age: Int) -> CGFloat {
        let level = CGFloat(levels[levels.count - 1 - age])
        switch look {
        case .breathing: return size
        case .shimmer: return (12 + level * 12) * scale
        case .live:
            let falloff = 1 - CGFloat(age) / CGFloat(Self.perSide + 1)
            return (12 + level * 40 * falloff * falloff) * scale
        }
    }
}
