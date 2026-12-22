#if os(iOS)
import SwiftUI
import WidgetKit
import MariaCore

// Maria's look for widgets and Live Activities. The app's own type and surfaces (DesignSystem, RoutineCard) stay in
// the app target; these are copies under their own names, so the widget extension compiles without the app.

/// Colours.
enum WidgetInk {
    static func color(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    /// The routine's start button.
    static var ember: Color { color(0xC8553D) }
    /// The done seal: deep wine with gold.
    static var sealDeep: Color { color(0x5B1A2E) }
    static var sealGold: Color { color(0xFFD27A) }
    /// The minutes ring on dark surfaces.
    static var peach: Color { color(0xE8B08A) }
    /// Live Activity background (the night before the sunrise).
    static var activityBackground: Color { color(0x1D1A35) }

    // The calm surface and text of buddy design v1.0 (copies of the app's `Tone` – the extension has no Shared/Theme)
    // for the colour scheme the view is drawn in: WidgetKit renders light and dark separately and sets `colorScheme`
    // for each, so the views read it from the environment. The idle widget sits on them.
    static func calmSurface(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0x1B2438 : 0xFFFFFF) }
    static func calmInk(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0xF5F7FC : 0x17213B) }
    static func calmInkSecondary(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0xB8C2D6 : 0x526078) }

    static var flame: LinearGradient {
        LinearGradient(colors: [color(0xFFE29A), color(0xFF7A3D)], startPoint: .top, endPoint: .bottom)
    }

    /// The sunrise's warm half – badges of routines.
    static var sunriseColors: [Color] { [color(0x6A4C93), color(0xD8664A), color(0xF6AE2D)] }

    static func palette(_ raw: String) -> [Color] {
        (Palette(rawValue: raw) ?? .dusk).hexStops.map { color($0) }
    }
}

/// Type: the system font for display (buddy design v1.0), rounded digits for numbers and time.
enum WidgetFont {
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
    }

    static func digits(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    static var eyebrow: Font { .system(size: 11, weight: .semibold) }
}

/// The still sunrise behind the morning routine (the Today card's surface): deep blue night giving way to ember and
/// gold, a soft sun low on the right.
struct WidgetSunrise: View {
    private static let points: [SIMD2<Float>] = [
        SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
        SIMD2<Float>(0, 0.5), SIMD2<Float>(0.55, 0.45), SIMD2<Float>(1, 0.5),
        SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1),
    ]
    private static let hexes: [UInt32] = [0x1F2A5A, 0x3B2C6B, 0x6A4C93, 0x4A2350, 0x9A3D52, 0xD8664A, 0x7A2A3A, 0xD06A3E, 0xF6AE2D]

    var body: some View {
        ZStack {
            MeshGradient(width: 3, height: 3, points: Self.points, colors: Self.hexes.map { WidgetInk.color($0) })
            GeometryReader { geo in
                Circle()
                    .fill(RadialGradient(colors: [WidgetInk.color(0xFFE7A8, 0.85), WidgetInk.color(0xF6AE2D, 0)],
                                         center: .center, startRadius: 0, endRadius: geo.size.width * 0.32))
                    .frame(width: geo.size.width * 0.64, height: geo.size.width * 0.64)
                    .position(x: geo.size.width * 0.92, y: geo.size.height * 1.02)
                    .blendMode(.plusLighter)
            }
            LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .topLeading, endPoint: .center)
        }
    }
}

/// A practice palette as a calm surface for white text (minutes, practices).
struct WidgetPaletteSurface: View {
    var palette: Palette = .stillwater

    var body: some View {
        let colors = palette.hexStops.map { WidgetInk.color($0) }
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: [.black.opacity(0.32), .black.opacity(0.05)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The calm surface of buddy design v1.0 (behind the breathing invitation), light or dark with the system.
struct WidgetCalmSurface: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        WidgetInk.calmSurface(colorScheme)
    }
}

/// Flame and days in a row in a small capsule.
struct WidgetStreakPill: View {
    let count: Int
    var accented = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(accented ? AnyShapeStyle(Color.primary) : AnyShapeStyle(WidgetInk.flame))
                .widgetAccentable()
            Text(verbatim: "\(count)")
                .font(WidgetFont.digits(14, weight: .bold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(accented ? 0 : 0.22)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tr("Streak: ", "Serie: ") + WidgetText.days(count)))
    }
}

/// A progress ring with something in its middle.
struct WidgetRing<Center: View>: View {
    var fraction: Double
    var accented = false
    var lineWidth: CGFloat = 6
    @ViewBuilder var center: () -> Center

    var body: some View {
        ZStack {
            Circle()
                .stroke(accented ? Color.primary.opacity(0.25) : Color.white.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(accented ? Color.primary : WidgetInk.peach, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            center()
        }
    }
}
#endif
