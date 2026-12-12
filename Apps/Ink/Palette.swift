import SwiftUI
#if canImport(UIKit)
import UIKit
typealias NativeColor = UIColor
#else
import AppKit
typealias NativeColor = NSColor
#endif

enum Palette {
    /// The palette as platform colours, for what SwiftUI does not style: bar appearances, window backgrounds.
    enum Native {
        static let canvas = adaptive(light: 0xFBFAF6, dark: 0x151514)
        static let ink = adaptive(light: 0x161614, dark: 0xF3F1EA)
        static let hairline = ink(0.15)

        static func canvas(_ alpha: CGFloat) -> NativeColor { adaptive(light: 0xFBFAF6, dark: 0x151514, alpha: alpha) }
        static func ink(_ alpha: CGFloat) -> NativeColor { adaptive(light: 0x161614, dark: 0xF3F1EA, alpha: alpha) }

        private static func adaptive(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> NativeColor {
            #if canImport(UIKit)
            UIColor { traits in rgb(traits.userInterfaceStyle == .dark ? dark : light, alpha: alpha) }
            #else
            NSColor(name: nil) { appearance in
                rgb(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light, alpha: alpha)
            }
            #endif
        }

        private static func rgb(_ hex: UInt32, alpha: CGFloat) -> NativeColor {
            let red = CGFloat((hex >> 16) & 0xFF) / 255, green = CGFloat((hex >> 8) & 0xFF) / 255, blue = CGFloat(hex & 0xFF) / 255
            #if canImport(UIKit)
            return UIColor(red: red, green: green, blue: blue, alpha: alpha)
            #else
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
            #endif
        }
    }

    static let canvas = color(Native.canvas)
    static let ink = color(Native.ink)
    static let secondary = color(Native.ink(0.62))
    static let tertiary = color(Native.ink(0.40))
    static let hairline = color(Native.hairline)
    static let dot = color(Native.ink(0.20))
    /// The home screen while the session is open: the colour of the dot iOS shows while the mic is on.
    static let live = Color(red: 0xE2 / 255, green: 0x53 / 255, blue: 0x1C / 255)
    /// A service or a setting that works, as a small dot beside its status.
    static let ready = Color(red: 0x3B / 255, green: 0x8C / 255, blue: 0x5A / 255)
    /// Ink on `live`, the same in light and dark.
    static let onLive = Color(red: 0xF3 / 255, green: 0xF1 / 255, blue: 0xEA / 255)

    private static func color(_ native: NativeColor) -> Color {
        #if canImport(UIKit)
        Color(uiColor: native)
        #else
        Color(nsColor: native)
        #endif
    }
}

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
}

extension Font {
    static func ink(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(InkFont.name(for: weight), fixedSize: size)
    }

    static func hand(_ size: CGFloat) -> Font {
        .custom(InkFont.hand, fixedSize: size)
    }
}
