import SwiftUI
import MariaCore

/// Glowing orb that grows on the inhale and softens on the exhale.
struct BreathOrb: View {
    let scale: Double
    let palette: Palette
    var size: CGFloat = 280

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.bottom.opacity(0.55 - Double(ring) * 0.15), palette.middle.opacity(0.05)],
                            center: .center, startRadius: 0, endRadius: size * 0.6
                        )
                    )
                    .scaleEffect(scale * (1 + Double(ring) * 0.16))
                    .opacity(1 - Double(ring) * 0.25)
                    .blur(radius: CGFloat(ring) * 6)
            }
            Circle()
                .fill(.white.opacity(0.18))
                .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
                .scaleEffect(scale * 0.78)
                .shadow(color: palette.bottom.opacity(0.6), radius: 30)
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.12), value: scale)
        .accessibilityHidden(true)
    }
}

/// Slowly pulsing halo for non-breathing segments.
struct RestHalo: View {
    let palette: Palette
    let progress: Double
    var size: CGFloat = 260

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = 0.92 + 0.06 * sin(t * 2 * .pi / 8)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [palette.bottom.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: size * 0.55))
                    .scaleEffect(pulse * 1.1)
                Circle()
                    .stroke(.white.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}
