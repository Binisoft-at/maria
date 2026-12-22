import SwiftUI
import MariaCore

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

extension Palette {
    var colors: [Color] { hexStops.map { Color(hex: $0) } }

    var top: Color { colors[0] }
    var middle: Color { colors[1] }
    var bottom: Color { colors[2] }

    /// Accent colour used for tints and icons.
    var tint: Color { middle }

    var ink: Color { prefersLightText ? .white : Color(hex: 0x1C1B2E) }
    var secondaryInk: Color { ink.opacity(0.72) }

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var softGradient: LinearGradient {
        LinearGradient(colors: colors.map { $0.opacity(0.85) }, startPoint: .top, endPoint: .bottom)
    }
}

extension PracticeKind {
    var tint: Color { defaultPalette.tint }
}

extension Mood {
    var color: Color {
        switch self {
        case .heavy: return Color(hex: 0x6C7A96)
        case .low: return Color(hex: 0x8FA3B5)
        case .okay: return Color(hex: 0xC9B37E)
        case .good: return Color(hex: 0xE8A86B)
        case .bright: return Color(hex: 0xF29E7A)
        }
    }
}
