import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// Buddy design v1.0 – the calm working layer (see docs/BUDDY_DESIGN.md).
// Page backgrounds, surfaces and text use these tokens; session and routine runs keep their own colour worlds.

/// Semantic colours. Light and dark follow the system (or the app's appearance setting); the watch is always dark.
enum Tone {
    static let background = dynamic(light: 0xF8F7F4, dark: 0x111727)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x1B2438)
    static let surfaceRaised = dynamic(light: 0xEFEEE9, dark: 0x25314A)
    static let textPrimary = dynamic(light: 0x17213B, dark: 0xF5F7FC)
    static let textSecondary = dynamic(light: 0x526078, dark: 0xB8C2D6)
    /// Decorative lines only – interactive outlines use `controlBorder`.
    static let divider = dynamic(light: 0xD8DDE5, dark: 0x3C4860)
    static let controlBorder = dynamic(light: 0x6D7890, dark: 0x9AA9C2)
    static let focus = dynamic(light: 0x2459AE, dark: 0xA8C8FF)
    static let successText = dynamic(light: 0x17653F, dark: 0x8DDAB0)
    static let warningText = dynamic(light: 0x825500, dark: 0xF1CD79)
    static let errorText = dynamic(light: 0xAD2636, dark: 0xFFABB4)
    /// Brand colour for marks and illustrations – not for text (use `accentText`).
    static let brand = dynamic(light: 0x8D53B7, dark: 0x8D53B7)
    static let accentText = dynamic(light: 0x70418F, dark: 0xD5B3F5)
    static let actionFill = dynamic(light: 0x70418F, dark: 0xD5B3F5)
    static let actionForeground = dynamic(light: 0xFFFFFF, dark: 0x17213B)
    static let subtleSurface = dynamic(light: 0xF0ECEF, dark: 0x25314A)
    static let onSubtle = dynamic(light: 0x17213B, dark: 0xF5F7FC)

    // The figure's own colours (illustration only – never text or button fills).
    static let buddyBody = Color(hex: 0xB38BDE)
    static let buddyHighlight = Color(hex: 0xDEC5F4)
    static let buddyShadow = Color(hex: 0x825BB0)
    static let buddyFace = Color(hex: 0x17213B)

    /// A colour that resolves per appearance (iOS: trait collection, macOS: effective appearance, watchOS: dark).
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        #if os(iOS)
        return Color(uiColor: UIColor { traits in
            platformColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
        #elseif os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            return platformColor(isDark ? dark : light)
        })
        #else
        return Color(hex: dark)
        #endif
    }

    #if os(iOS)
    private static func platformColor(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    #elseif os(macOS)
    private static func platformColor(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    #endif
}

/// Spacing scale (pt): 4, 8, 12, 16, 20, 24, 32, 40 (48 and 64 for rare large breaks).
enum Gap {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 40
    /// Side margin of a page (iPhone).
    static let page: CGFloat = 20
    /// Inner padding of a card.
    static let cardPadding: CGFloat = 20
}

/// Corner radii (continuous corners).
enum Corner {
    static let card: CGFloat = 24
    static let small: CGFloat = 16
    static let button: CGFloat = 16
}

/// Motion durations (seconds). Under Reduce Motion the figure stays still; state changes stay visible as text.
enum Pace {
    static let fast = 0.16
    static let standard = 0.24
    /// One nod or an opening hand.
    static let gesture = 0.6
    /// The longest a confirmed-success reaction may last.
    static let celebrationMax = 0.9
    /// The optional, very slow body rhythm of a hero figure.
    static let idlePeriod = 6.0

    /// UI transitions: cubic-bezier(0.2, 0, 0, 1), 240 ms.
    static var ui: Animation { .timingCurve(0.2, 0, 0, 1, duration: standard) }
    /// Small UI changes: the same curve, 160 ms.
    static var fastUI: Animation { .timingCurve(0.2, 0, 0, 1, duration: fast) }
}
