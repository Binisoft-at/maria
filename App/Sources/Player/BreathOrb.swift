import SwiftUI
import MariaCore

/// Glowing orb that grows on the inhale and softens on the exhale.
///
/// Drawn from gradients only – no blur, no shadow and no implicit animation: the orb is redrawn up to 30 times a
/// second (the caller drives `scale` from a TimelineView), and blurs or shadows would each cost an offscreen pass
/// per frame. The soft edges come from gradients that fade to clear.
struct BreathOrb: View {
    let scale: Double
    let palette: Palette
    var size: CGFloat = 280

    var body: some View {
        ZStack {
            // The glow around the core (in place of a shadow).
            Circle()
                .fill(
                    RadialGradient(
                        gradient: Gradient(stops: [
                            .init(color: palette.bottom.opacity(0.5), location: 0.5),
                            .init(color: palette.bottom.opacity(0.18), location: 0.72),
                            .init(color: palette.bottom.opacity(0), location: 1),
                        ]),
                        center: .center, startRadius: 0, endRadius: size * 0.5
                    )
                )
                .scaleEffect(scale)
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .fill(
                        RadialGradient(
                            gradient: Gradient(stops: [
                                .init(color: palette.bottom.opacity(0.5 - Double(ring) * 0.14), location: 0),
                                .init(color: palette.middle.opacity(0.08), location: 0.72),
                                .init(color: palette.middle.opacity(0), location: 1),
                            ]),
                            center: .center, startRadius: 0, endRadius: size * 0.5
                        )
                    )
                    .scaleEffect(scale * (1 + Double(ring) * 0.16))
                    .opacity(1 - Double(ring) * 0.25)
            }
            Circle()
                .fill(.white.opacity(0.18))
                .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
                .scaleEffect(scale * 0.78)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
