import SwiftUI
import MariaCore

/// The vivid colour worlds of a routine run – one per kind of step: many stops each, for a slowly moving mesh behind
/// the step and the glow that runs around the screen's edge. iPhone, Mac and Apple Watch.
enum VividPalette: String, CaseIterable, Hashable, Sendable {
    /// Cold shower: icy cyan, electric blue, violet.
    case ice
    /// Plank and other challenges: fire orange, magenta, gold.
    case fire
    /// Wim Hof breathing: teal, green, lime.
    case breath
    /// Prayer: dawn rose, amber, lavender.
    case dawn
    /// Water and other things to tick off: fresh mint and sky.
    case fresh
    /// Brushing teeth: cool mint, aqua, a touch of lilac.
    case mint
    /// Incantations and affirmations: magenta, violet, cyan.
    case aurora
    /// Any other timer: the whole rainbow.
    case electric
    /// The end of a run: sunrise.
    case sunrise

    /// Twelve stops, dark to light – the mesh mixes them in its own order.
    var meshHex: [UInt32] {
        switch self {
        case .ice:
            return [0x03122E, 0x061A40, 0x0A4D8C, 0x3A0CA3, 0x4361EE, 0x7209B7, 0x0096C7, 0x00B4D8, 0x48CAE4, 0x4CC9F0, 0x90E0EF, 0x00F5D4]
        case .fire:
            return [0x2B0510, 0x3D0814, 0x6A040F, 0x9D0208, 0xD00070, 0xDC2F02, 0xFF006E, 0xE85D04, 0xF48C06, 0xFAA307, 0xFFBA08, 0xFFD60A]
        case .breath:
            return [0x02211F, 0x03312E, 0x1B4965, 0x006D77, 0x0FA3B1, 0x38A3A5, 0x2EC4B6, 0x57CC99, 0x48BFE3, 0x80ED99, 0xB8F2E6, 0xC7F464]
        case .dawn:
            return [0x1E1036, 0x2D1B4E, 0x6B2D5C, 0x9D4EDD, 0xC9668A, 0xE07A9F, 0xF08A9B, 0xF4A261, 0xB8A1E3, 0xFFB677, 0xFFD6A5, 0xFFE5EC]
        case .fresh:
            return [0x041F2B, 0x062A3A, 0x0B6E8A, 0x5390D9, 0x6930C3, 0x48BFE3, 0x56CFE1, 0x3DDC97, 0x64DFDF, 0x72EFDD, 0x80FFDB, 0xCFFAFE]
        case .mint:
            return [0x06201C, 0x0B2B26, 0x1B998B, 0x4EA8DE, 0x7B6CF6, 0x3BCEAC, 0x2DE1C2, 0x7FDEFF, 0xB8B8FF, 0xA1FCDF, 0xC5F9D7, 0xE8FFF7]
        case .aurora:
            return [0x0A0020, 0x10002B, 0x240046, 0x3A0CA3, 0x7B2CBF, 0xB5179E, 0xF72585, 0x4895EF, 0x4CC9F0, 0xE0AAFF, 0xFF9ECD, 0x9BF6FF]
        case .electric:
            return [0x0B0C2A, 0x14213D, 0x3A0CA3, 0x3A86FF, 0x8338EC, 0xFF006E, 0xFB5607, 0xFFBE0B, 0x06D6A0, 0x4CC9F0, 0xF15BB5, 0xFEE440]
        case .sunrise:
            return [0x140F33, 0x1A1A40, 0x3D2C8D, 0x7A0BC0, 0xFA58B6, 0xF25C54, 0xF4845F, 0xF7B267, 0xFF9E7D, 0xFFD97D, 0xFFC2D1, 0xFFF1C1]
        }
    }

    /// The edge glow: a loop of colours around the frame (the last one meets the first).
    var edgeHex: [UInt32] {
        switch self {
        case .ice: return [0x00F5FF, 0x4CC9F0, 0x4361EE, 0x7209B7, 0xB5179E, 0x48CAE4, 0x90E0EF]
        case .fire: return [0xFFBA08, 0xF48C06, 0xFF006E, 0xD00070, 0xDC2F02, 0xFFD60A, 0xFF7B00]
        case .breath: return [0x2EC4B6, 0x80ED99, 0xC7F464, 0x57CC99, 0x0FA3B1, 0x48BFE3, 0x9BF6FF]
        case .dawn: return [0xFFB677, 0xF08A9B, 0xC77DFF, 0xB8A1E3, 0xFFD6A5, 0xFF8FAB, 0xF4A261]
        case .fresh: return [0x80FFDB, 0x64DFDF, 0x56CFE1, 0x5390D9, 0x6930C3, 0x72EFDD, 0x3DDC97]
        case .mint: return [0xA1FCDF, 0x2DE1C2, 0x7FDEFF, 0xB8B8FF, 0xC5F9D7, 0x3BCEAC, 0x7B6CF6]
        case .aurora: return [0xF72585, 0xB5179E, 0x7209B7, 0x4CC9F0, 0x4895EF, 0xE0AAFF, 0xFF9ECD]
        case .electric: return [0x3A86FF, 0x8338EC, 0xFF006E, 0xFB5607, 0xFFBE0B, 0x06D6A0, 0x4CC9F0]
        case .sunrise: return [0xFFD97D, 0xFF9E7D, 0xFA58B6, 0x7A0BC0, 0x4CC9F0, 0xF7B267, 0xF25C54]
        }
    }

    var mesh: [Color] { meshHex.map { Color(hex: $0) } }

    /// A closed loop for an angular gradient.
    var edge: [Color] {
        let colors = edgeHex.map { Color(hex: $0) }
        return colors + [colors[0]]
    }

    /// The same loop, turned by half – a second glow layer that runs against the first.
    var edgeCounter: [Color] {
        let colors = edgeHex.map { Color(hex: $0) }
        let half = colors.count / 2
        let turned = Array(colors[half...] + colors[..<half])
        return turned + [turned[0]]
    }

    /// The colour of buttons and highlights.
    var accent: Color {
        switch self {
        case .ice: return Color(hex: 0x4361EE)
        case .fire: return Color(hex: 0xE85D04)
        case .breath: return Color(hex: 0x0F9DA8)
        case .dawn: return Color(hex: 0xC9668A)
        case .fresh: return Color(hex: 0x1FA2A0)
        case .mint: return Color(hex: 0x1B998B)
        case .aurora: return Color(hex: 0xB5179E)
        case .electric: return Color(hex: 0x8338EC)
        case .sunrise: return Color(hex: 0xF25C54)
        }
    }

    /// Deep shade behind the clock, so white digits always read.
    var deep: Color { Color(hex: meshHex[1]) }

    /// The big digits: white at the top, melting into a light tint of the step.
    var digits: [Color] {
        let tint = Color(hex: edgeHex[0])
        return [.white, .white.mix(with: tint, by: 0.25), .white.mix(with: tint, by: 0.55)]
    }

    /// The last seconds: the digits warm up.
    static var hotDigits: [Color] { [.white, Color(hex: 0xFFE27A), Color(hex: 0xFF8A5B)] }

    /// Done: the digits take the step's colours.
    var doneDigits: [Color] {
        let colors = edgeHex.map { Color(hex: $0) }
        return [.white, colors[0].mix(with: .white, by: 0.35), colors[2].mix(with: .white, by: 0.25)]
    }

    /// A little gradient of the step's own colours – progress bars, chips, the step strip.
    var ribbon: LinearGradient {
        LinearGradient(colors: Array(edge.prefix(4)), startPoint: .leading, endPoint: .trailing)
    }
}

extension RoutineStep {
    /// The colour world of the step: by what it does, then by how it runs.
    var vividPalette: VividPalette {
        switch effect {
        case .cold: return .ice
        case .plank: return .fire
        case .wimHof: return .breath
        case .prayer: return .dawn
        case .water: return .fresh
        case .teeth: return .mint
        case .affirmation: return .aurora
        case .other:
            switch kind {
            case .check: return .fresh
            case .timer: return .electric
            case .challenge: return .fire
            case .breathing: return .breath
            case .prayer: return .dawn
            case .audio: return .aurora
            }
        }
    }
}

/// The full-bleed sky of a routine step: a 4 × 4 mesh of the palette's colours drifting slowly – brighter towards
/// the edges, deeper in the middle where the clock sits. Still with Reduce Motion, paused in the background and
/// when the screen dims.
struct VividBackdrop: View {
    var palette: VividPalette
    var animated: Bool = true
    /// 0 … 1 – how lively the drift is.
    var energy: Double = 0.6
    /// Frames per second while it drifts.
    var frameRate: Double = 20
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        let moves = animated && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / max(1, frameRate), paused: !moves || scenePhase != .active || luminanceReduced)) { context in
            mesh(time: moves ? context.date.timeIntervalSinceReferenceDate : 0)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func mesh(time: Double) -> some View {
        let c = palette.mesh
        let t = time * (0.05 + 0.25 * max(0, min(1, energy)))
        let k = 0.05 + 0.07 * max(0, min(1, energy))
        func p(_ x: Double, _ y: Double) -> SIMD2<Float> { SIMD2(Float(x), Float(y)) }
        let third = 1.0 / 3.0
        let points: [SIMD2<Float>] = [
            p(0, 0), p(third + k * sin(t * 0.8), 0), p(2 * third + k * cos(t * 0.7), 0), p(1, 0),
            p(0, third + k * cos(t * 0.9)), p(third + k * sin(t * 1.1), third + k * cos(t * 0.6)),
            p(2 * third + k * cos(t * 0.9), third + k * sin(t * 1.2)), p(1, third + k * sin(t * 0.75)),
            p(0, 2 * third + k * sin(t * 0.65)), p(third + k * cos(t * 1.05), 2 * third + k * sin(t * 0.85)),
            p(2 * third + k * sin(t * 0.95), 2 * third + k * cos(t * 1.15)), p(1, 2 * third + k * cos(t * 0.7)),
            p(0, 1), p(third + k * cos(t * 0.6), 1), p(2 * third + k * sin(t * 0.9), 1), p(1, 1),
        ]
        // Bright, saturated colours along the border; the four inner points take the deeper ones.
        let colors: [Color] = [
            c[9], c[6], c[10], c[7],
            c[4], c[1], c[2], c[8],
            c[11], c[3], c[0], c[5],
            c[7], c[10], c[6], c[9].mix(with: c[4], by: 0.4),
        ]
        return MeshGradient(width: 4, height: 4, points: points, colors: colors, smoothsColors: true)
    }
}

/// The glow along the screen's edge that carries all motion of a routine step – light bleeding inward from the
/// frame, and the step's clock: with a `ring` it fills clockwise from 12 o'clock as the step's time passes (full at
/// what the step should or is expected to take, see `RoutineTimeRing`), the rest stays faint; past a goal a second lap
/// runs inside it and the record waits as a gold dot. Without a ring the whole frame glows evenly. `reach` says how
/// far it comes in (a breath, the last seconds, a step done). The colours stand still: where the light has got to is
/// the time. No blur: the soft fall-off comes from overlapping strokes.
struct MariaEdgeGlow: View {
    var palette: VividPalette
    /// 0 … 1: how far inward the glow reaches.
    var reach: Double
    /// 0 … 1: brightness.
    var intensity: Double = 1
    /// The step's time against its goal or expected length (nil: nothing to measure – the whole frame glows).
    var ring: RoutineTimeRing?
    /// The display's corner radius.
    var cornerRadius: CGFloat = 54
    /// Strokes stacked inward; fewer on small screens.
    var layers: Int = 14

    /// How much of the light the part of the frame still to come keeps.
    static let trackShare = 0.22

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        guard size.width > 20, size.height > 20 else { return }
        let rect = CGRect(origin: .zero, size: size)
        let unit = min(size.width, size.height)
        let clamped = CGFloat(max(0, min(1, reach)))
        let depth = unit * (0.03 + 0.30 * clamped)
        let count = max(4, layers)
        let level = max(0, min(1, intensity))
        let center = CGPoint(x: rect.midX, y: rect.midY)
        // Both colour loops start at 12 o'clock and stand still.
        let primary = GraphicsContext.Shading.conicGradient(Gradient(colors: palette.edge), center: center, angle: .degrees(-90))
        let counter = GraphicsContext.Shading.conicGradient(Gradient(colors: palette.edgeCounter), center: center, angle: .degrees(-50))
        let filled = ring.map { max(0, min(1, $0.fraction)) } ?? 1
        let track = ring == nil ? 1 : Self.trackShare

        for i in 0..<count {
            let f = CGFloat(i) / CGFloat(count)
            // Each stroke overlaps the next two: the fall-off is smooth, not stepped.
            let width = depth / CGFloat(count) * 2.6 + 1
            let path = Self.trace(rect, inset: depth * f + width / 2, radius: cornerRadius)
            let fade = pow(1 - Double(f), 1.8)
            let shading = i.isMultiple(of: 2) ? primary : counter
            var faint = context
            faint.opacity = level * 0.5 * fade * track
            faint.stroke(path, with: shading, lineWidth: width)
            if ring != nil, filled > 0.001 {
                var lit = context
                lit.opacity = level * 0.5 * fade
                lit.stroke(path.trimmedPath(from: 0, to: filled), with: shading, style: StrokeStyle(lineWidth: width, lineCap: .butt))
            }
        }
        // The bright rim right at the edge.
        let rimWidth = 2 + 3 * clamped
        let rim = Self.trace(rect, inset: rimWidth / 2, radius: cornerRadius)
        var faintRim = context
        faintRim.opacity = (0.55 + 0.45 * level) * track
        faintRim.stroke(rim, with: primary, lineWidth: rimWidth)
        if let ring {
            drawRing(&context, ring, rect: rect, rim: rim, rimWidth: rimWidth, primary: primary, level: level)
        } else {
            var hairline = context
            hairline.blendMode = .plusLighter
            hairline.stroke(Self.trace(rect, inset: 0.5, radius: cornerRadius), with: .color(.white.opacity(0.35 * level)), lineWidth: 1)
        }
    }

    /// The time gone along the edge: the rim bright in the step's colours up to now with a white tip, the goal as a
    /// notch at 12 o'clock, a second lap in white gold inside it, the record as a gold dot.
    private func drawRing(_ context: inout GraphicsContext, _ ring: RoutineTimeRing, rect: CGRect, rim: Path, rimWidth: CGFloat,
                          primary: GraphicsContext.Shading, level: Double) {
        let fraction = max(0, min(1, ring.fraction))
        if fraction > 0.001 {
            var lit = context
            lit.opacity = 0.55 + 0.45 * level
            lit.stroke(rim.trimmedPath(from: 0, to: fraction), with: primary, style: StrokeStyle(lineWidth: rimWidth + 1, lineCap: .butt))
            var hairline = context
            hairline.blendMode = .plusLighter
            hairline.stroke(Self.trace(rect, inset: 0.5, radius: cornerRadius).trimmedPath(from: 0, to: fraction),
                            with: .color(.white.opacity(0.35 * level)), lineWidth: 1)
        }
        let lapInset = rimWidth + 6
        if ring.isGoal {
            // The goal: a short white notch across the frame at 12 o'clock.
            var notch = Path()
            notch.move(to: CGPoint(x: rect.midX, y: rect.minY))
            notch.addLine(to: CGPoint(x: rect.midX, y: rect.minY + lapInset + rimWidth * 2))
            var mark = context
            mark.opacity = 0.9
            mark.stroke(notch, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        let overtime = max(0, min(1, ring.overtime))
        if overtime > 0.001 {
            let lap = Self.trace(rect, inset: lapInset, radius: cornerRadius).trimmedPath(from: 0, to: overtime)
            context.stroke(lap, with: .linearGradient(Gradient(colors: [.white, .yellow, .orange]),
                                                      startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)),
                           style: StrokeStyle(lineWidth: rimWidth + 1, lineCap: .round))
        }
        // The record: a gold dot where it lies – one past the goal shows once the second lap has begun.
        if let mark = ring.mark, !ring.markOnSecondLap || overtime > 0 {
            let inset = ring.markOnSecondLap ? lapInset : rimWidth / 2
            if let point = Self.trace(rect, inset: inset, radius: cornerRadius).trimmedPath(from: 0, to: max(0.001, mark)).currentPoint {
                Self.dot(&context, at: point, size: rimWidth * 2 + 6, color: .yellow)
            }
        }
        // Where the time is now: a white tip on the lap that runs.
        let running = overtime > 0.001 ? overtime : fraction
        if running > 0.001, running < 0.999 {
            let inset = overtime > 0.001 ? lapInset : rimWidth / 2
            if let point = Self.trace(rect, inset: inset, radius: cornerRadius).trimmedPath(from: 0, to: running).currentPoint {
                Self.dot(&context, at: point, size: rimWidth * 2 + 4, color: .white)
            }
        }
    }

    private static func dot(_ context: inout GraphicsContext, at point: CGPoint, size: CGFloat, color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)), with: .color(color))
    }

    /// The frame `inset` points inside the edge as one line from 12 o'clock, clockwise – the way the time runs.
    static func trace(_ rect: CGRect, inset: CGFloat, radius: CGFloat) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        guard r.width > 1, r.height > 1 else { return Path() }
        let corner = max(0, min(radius - inset, min(r.width, r.height) / 2))
        var path = Path()
        path.move(to: CGPoint(x: r.midX, y: r.minY))
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: corner)
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: corner)
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: corner)
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.midX, y: r.minY), radius: corner)
        path.addLine(to: CGPoint(x: r.midX, y: r.minY))
        return path
    }
}
