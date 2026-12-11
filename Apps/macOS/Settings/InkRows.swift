import SwiftUI

/// A group of settings, as on the iPhone: a title in faint ink over flat rows, a note under them.
struct InkSection<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title)
                    .font(.ink(13, .medium))
                    .foregroundStyle(Palette.tertiary)
                    .padding(.bottom, 2)
            }
            content
            if let note { InkNote(note) }
        }
        .padding(.top, 22)
    }
}

/// One row on the canvas, above a hairline.
struct InkRowBox<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content.padding(.vertical, 12)
            Divider().overlay(Palette.hairline)
        }
    }
}

/// A title, an optional line under it, and a control at the trailing edge.
struct InkRow<Trailing: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        InkRowBox {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ink(15))
                    if let detail {
                        Text(detail)
                            .font(.ink(13))
                            .foregroundStyle(Palette.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                trailing
            }
        }
    }
}

/// Small print under a row; `warning` for something that went wrong.
struct InkNote: View {
    let text: String
    let warning: Bool

    init(_ text: String, warning: Bool = false) {
        self.text = text
        self.warning = warning
    }

    var body: some View {
        Text(text)
            .font(.ink(13))
            .foregroundStyle(warning ? Palette.live : Palette.tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}

/// The ink tick in a ring, for a permission already given.
struct GrantedMark: View {
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().strokeBorder(Palette.ink, lineWidth: 1.5)
                Image(decorative: "InkTick")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 12)
            }
            .frame(width: 22, height: 22)
            Text("อนุญาตแล้ว").font(.ink(14))
        }
        .accessibilityElement(children: .combine)
    }
}

/// A word in a thin ink ring beside a title, such as แนะนำ or กำลังใช้.
struct InkBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ink(11, .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1))
    }
}

/// A symbol in ink that acts on its row; faint while disabled.
struct InkIconButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let symbol: String
    var size: CGFloat = 14
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(isEnabled ? Palette.ink : Palette.hairline)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .help(help)
        .accessibilityLabel(help)
    }
}
