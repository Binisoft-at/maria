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

/// The animated "breathing sky" behind sessions, cards and the watch app.
struct MariaBackdrop: View {
    var palette: Palette
    var animated: Bool = true
    /// 0…1 – how much the mesh moves.
    var energy: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if animated && !reduceMotion {
            // A slow drift: 20 fps is plenty, and it stops while the app isn't in front.
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: scenePhase != .active)) { context in
                mesh(time: context.date.timeIntervalSinceReferenceDate)
            }
        } else {
            mesh(time: 0)
        }
    }

    private func mesh(time: Double) -> some View {
        let t = time * 0.12 * energy
        let c = palette.colors
        func p(_ x: Double, _ y: Double) -> SIMD2<Float> { SIMD2(Float(x), Float(y)) }
        let points: [SIMD2<Float>] = [
            p(0, 0), p(0.5 + 0.12 * sin(t * 0.9), 0), p(1, 0),
            p(0, 0.5 + 0.1 * cos(t * 0.7)), p(0.5 + 0.18 * sin(t), 0.5 + 0.16 * cos(t * 1.3)), p(1, 0.5 + 0.1 * sin(t * 0.8)),
            p(0, 1), p(0.5 + 0.12 * cos(t * 1.1), 1), p(1, 1),
        ]
        let colors: [Color] = [
            c[0], c[0].mix(with: c[1], by: 0.35), c[0].mix(with: c[1], by: 0.6),
            c[1].mix(with: c[0], by: 0.25), c[1], c[1].mix(with: c[2], by: 0.4),
            c[2].mix(with: c[1], by: 0.3), c[2], c[2].mix(with: c[1], by: 0.5),
        ]
        return MeshGradient(width: 3, height: 3, points: points, colors: colors, smoothsColors: true)
            .ignoresSafeArea()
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
