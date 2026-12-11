import SwiftUI
import WaoCore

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
