import SwiftUI
import MariaCore

/// The visual motif of a practice's generated artwork.
enum ArtMotif {
    case hills
    case waves
    case night
    case rings
    case rays

    init(kind: PracticeKind) {
        switch kind {
        case .sleep, .bodyScan: self = .night
        case .breathing: self = .rings
        case .prayer: self = .rays
        case .anchor, .breakProtocol: self = .waves
        case .visualization: self = .rays
        default: self = .hills
        }
    }
}

/// Deterministic random numbers for artwork – the same seed paints the same picture on every device.
struct ArtRandom {
    private var state: UInt64

    init(_ seed: String) {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        state = hash == 0 ? 0x9E3779B97F4A7C15 : hash
    }

    /// 0…1
    mutating func next() -> Double {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return Double((state &* 2685821657736338717) >> 11) / Double(UInt64(1) << 53)
    }

    mutating func range(_ lower: Double, _ upper: Double) -> Double {
        lower + (upper - lower) * next()
    }
}

/// Generated landscape for a practice: sky, glowing orb and layered terrain in the practice's palette.
struct PracticeArt: View {
    var seed: String
    var palette: Palette
    var motif: ArtMotif = .hills
    /// Slowly drifting terrain (player background).
    var animated: Bool = false
    /// The sun/moon. The player hides it so it never competes with the breathing orb or the words.
    var showsOrb: Bool = true
    /// Holds the drift still (a paused session, eyes-closed mode) – it continues from the same picture, no jump.
    var paused: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// When the drift was held still, and how long it has been held in all – the picture continues where it stopped.
    @State private var frozenAt: Date?
    @State private var frozenTotal: TimeInterval = 0

    private var isFrozen: Bool { paused || scenePhase != .active }

    var body: some View {
        if animated && !reduceMotion {
            // The terrain drifts a few pixels a second: ten frames are plenty and keep the GPU (and battery) calm.
            TimelineView(.animation(minimumInterval: 1.0 / 10.0, paused: isFrozen)) { context in
                canvas(time: driftTime(context.date))
            }
            .onChange(of: isFrozen, initial: true) { _, frozen in
                if frozen {
                    if frozenAt == nil { frozenAt = Date() }
                } else if let since = frozenAt {
                    frozenTotal += Date().timeIntervalSince(since)
                    frozenAt = nil
                }
            }
        } else {
            canvas(time: 0)
        }
    }

    private func driftTime(_ date: Date) -> Double {
        (frozenAt ?? date).timeIntervalSinceReferenceDate - frozenTotal
    }

    private func canvas(time: Double) -> some View {
        Canvas(rendersAsynchronously: animated) { context, size in
            PracticeArt.paint(context: &context, size: size, seed: seed, palette: palette, motif: motif, time: time, showsOrb: showsOrb)
        }
        .accessibilityHidden(true)
    }

    static func paint(context: inout GraphicsContext, size: CGSize, seed: String, palette: Palette, motif: ArtMotif, time: Double, showsOrb: Bool = true) {
        guard size.width > 1, size.height > 1 else { return }
        var rng = ArtRandom(seed)
        let c = palette.colors
        let w = size.width
        let h = size.height
        let unit = min(w, h)

        // Sky
        let skyTop = motif == .night ? c[0].mix(with: .black, by: 0.35) : c[0]
        let sky = Gradient(stops: [
            .init(color: skyTop, location: 0),
            .init(color: c[1].mix(with: c[2], by: 0.25), location: 0.55),
            .init(color: c[2].mix(with: .white, by: 0.12), location: 1),
        ])
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: w * 0.35, y: h)))

        // Stars
        if motif == .night {
            for _ in 0..<38 {
                let x = rng.next() * w
                let y = rng.next() * h * 0.55
                let r = rng.range(0.6, 1.8) * unit / 400
                let twinkle = 0.45 + 0.4 * sin(time * 0.8 + x)
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(twinkle)))
            }
        }

        // Orb with glow
        let orbX = w * rng.range(0.24, 0.76)
        let orbY = h * rng.range(0.2, 0.38)
        let radius = unit * rng.range(0.11, 0.17)
        let glowColor = c[2].mix(with: .white, by: 0.45)
        let glowRadius = radius * 3.4
        if showsOrb {
            context.fill(
                Path(ellipseIn: CGRect(x: orbX - glowRadius, y: orbY - glowRadius, width: glowRadius * 2, height: glowRadius * 2)),
                with: .radialGradient(Gradient(colors: [glowColor.opacity(0.55), glowColor.opacity(0)]), center: CGPoint(x: orbX, y: orbY), startRadius: radius * 0.6, endRadius: glowRadius)
            )
            if motif == .rays {
                for i in 0..<9 {
                    let angle = Double(i) / 9 * .pi * 2 + time * 0.02
                    var ray = Path()
                    ray.move(to: CGPoint(x: orbX, y: orbY))
                    ray.addLine(to: CGPoint(x: orbX + cos(angle - 0.06) * glowRadius * 1.6, y: orbY + sin(angle - 0.06) * glowRadius * 1.6))
                    ray.addLine(to: CGPoint(x: orbX + cos(angle + 0.06) * glowRadius * 1.6, y: orbY + sin(angle + 0.06) * glowRadius * 1.6))
                    ray.closeSubpath()
                    context.fill(ray, with: .color(.white.opacity(0.07)))
                }
            }
            if motif == .rings {
                for ring in 1...4 {
                    let pulse = 1 + 0.04 * sin(time * 0.9 - Double(ring))
                    let rr = radius * (1 + Double(ring) * 0.55) * pulse
                    context.stroke(Path(ellipseIn: CGRect(x: orbX - rr, y: orbY - rr, width: rr * 2, height: rr * 2)),
                                   with: .color(.white.opacity(0.22 - Double(ring) * 0.04)), lineWidth: max(1, unit / 260))
                }
            }
            let orbRect = CGRect(x: orbX - radius, y: orbY - radius, width: radius * 2, height: radius * 2)
            var disc = Path(ellipseIn: orbRect)
            if motif == .night {
                // A real crescent: the disc minus an offset disc, so the sky shows through.
                let shift = radius * 0.62
                disc = disc.subtracting(Path(ellipseIn: orbRect.offsetBy(dx: shift, dy: -shift * 0.4)))
            }
            context.fill(disc, with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0.96), glowColor.opacity(0.92)]),
                startPoint: CGPoint(x: orbRect.minX, y: orbRect.minY), endPoint: CGPoint(x: orbRect.maxX, y: orbRect.maxY)))
        }

        // Terrain layers, back to front
        let layers = motif == .waves ? 5 : 4
        for layer in 0..<layers {
            let depth = Double(layer) / Double(max(1, layers - 1))
            let baseY = h * (0.5 + 0.38 * depth) + (motif == .waves ? h * 0.04 : 0)
            let amplitude = h * (motif == .waves ? rng.range(0.012, 0.03) : rng.range(0.04, 0.085)) * (1.1 - depth * 0.4)
            let frequency = motif == .waves ? rng.range(2.2, 3.6) : rng.range(0.8, 1.9)
            let phase = rng.next() * .pi * 2 + time * (0.04 + 0.03 * Double(layer))
            var path = Path()
            path.move(to: CGPoint(x: 0, y: h))
            var x = 0.0
            let step = max(3, w / 90)
            while x <= w + step {
                let t = x / w * .pi * 2
                let y = baseY + amplitude * sin(frequency * t + phase) + amplitude * 0.35 * sin(2.7 * frequency * t + phase * 1.6)
                path.addLine(to: CGPoint(x: x, y: y))
                x += step
            }
            path.addLine(to: CGPoint(x: w, y: h))
            path.closeSubpath()
            let far = c[1].mix(with: c[2], by: 0.45)
            let near = c[0].mix(with: .black, by: 0.3)
            let tone = far.mix(with: near, by: depth)
            context.fill(path, with: .linearGradient(
                Gradient(colors: [tone.opacity(0.62 + 0.38 * depth), tone.mix(with: .black, by: 0.12)]),
                startPoint: CGPoint(x: 0, y: baseY - amplitude), endPoint: CGPoint(x: 0, y: h)))
            if motif == .waves && layer < layers - 1 {
                context.stroke(path, with: .color(.white.opacity(0.1 + 0.05 * (1 - depth))), lineWidth: max(0.8, unit / 400))
            }
        }
    }
}

extension Practice {
    var artSeed: String { externalID.isEmpty ? uuid.uuidString : externalID }
    var artMotif: ArtMotif { ArtMotif(kind: kind) }
}

extension PracticeSpec {
    var artMotif: ArtMotif { ArtMotif(kind: kind) }
}

extension Situation {
    var artSeed: String { externalID.isEmpty ? uuid.uuidString : externalID }
}
