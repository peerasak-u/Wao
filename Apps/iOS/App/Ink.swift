import SwiftUI
import UIKit

extension InkFont {
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular, fallback: UIFont.Weight = .regular) -> UIFont {
        UIFont(name: name(for: weight), size: size) ?? .systemFont(ofSize: size, weight: fallback)
    }
}

extension View {
    /// A page's content on an iPad: a centred column, so a row's label and its value stay within reach of each
    /// other. On a phone the column is wider than the screen and changes nothing.
    func readableColumn() -> some View {
        frame(maxWidth: 640).frame(maxWidth: .infinity)
    }

    /// A page's title: `mode` on a phone. On an iPad the title is inline, over the centred column, rather than large
    /// at the screen's left edge, far from the content.
    func pageTitleDisplayMode(_ mode: NavigationBarItem.TitleDisplayMode) -> some View {
        modifier(PageTitleDisplayMode(mode: mode))
    }
}

private struct PageTitleDisplayMode: ViewModifier {
    let mode: NavigationBarItem.TitleDisplayMode
    @Environment(\.horizontalSizeClass) private var width

    func body(content: Content) -> some View {
        content.navigationBarTitleDisplayMode(width == .regular ? .inline : mode)
    }
}

/// A note written beside something, with a curved arrow pointing back at it.
struct HandNote<Content: View>: View {
    enum Pointing { case left }

    var pointing: Pointing?
    var size: CGFloat = 17
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            if pointing != nil {
                Image(decorative: "InkArrow")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 44)
                    .scaleEffect(x: -1)
            }
            content
                .font(.hand(size))
        }
    }
}
