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

/// The glow along the screen's edge that carries all motion of a routine step – like light bleeding inward from the
/// frame: several stacked strokes of turning, many-coloured angular gradients, fading towards the middle.
/// `reach` says how far it comes in (progress, a breath, the last seconds); `phase` turns its colours (frozen while
/// paused). No blur: the soft fall-off comes from overlapping strokes.
struct MariaEdgeGlow: View {
    var palette: VividPalette
    /// 0 … 1: how far inward the glow reaches.
    var reach: Double
    /// 0 … 1: brightness.
    var intensity: Double = 1
    /// Turns the colours around the frame (degrees).
    var phase: Double = 0
    /// The display's corner radius.
    var cornerRadius: CGFloat = 54
    /// Strokes stacked inward; fewer on small screens.
    var layers: Int = 14

    var body: some View {
        GeometryReader { geo in
            let unit: CGFloat = min(geo.size.width, geo.size.height)
            let clamped = CGFloat(max(0, min(1, reach)))
            let depth: CGFloat = unit * (0.03 + 0.30 * clamped)
            let count = max(4, layers)
            let primary = AngularGradient(gradient: Gradient(colors: palette.edge), center: .center, angle: .degrees(phase))
            let counter = AngularGradient(gradient: Gradient(colors: palette.edgeCounter), center: .center, angle: .degrees(-phase * 0.7 + 40))
            let level: Double = max(0, min(1, intensity))
            ZStack {
                ForEach(0..<count, id: \.self) { i in
                    let f = CGFloat(i) / CGFloat(count)
                    let inset: CGFloat = depth * f
                    // Each stroke overlaps the next two: the fall-off is smooth, not stepped.
                    let width: CGFloat = depth / CGFloat(count) * 2.6 + 1
                    let fade: Double = pow(1 - Double(f), 1.8)
                    RoundedRectangle(cornerRadius: max(2, cornerRadius - inset), style: .continuous)
                        .strokeBorder(i.isMultiple(of: 2) ? primary : counter, lineWidth: width)
                        .padding(inset)
                        .opacity(level * 0.5 * fade)
                }
                // The bright rim right at the edge.
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(primary, lineWidth: 2 + 3 * clamped)
                    .opacity(0.55 + 0.45 * level)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.35 * level), lineWidth: 1)
                    .blendMode(.plusLighter)
            }
            // One Metal-drawn layer instead of a stack of translucent full-screen layers to composite every frame.
            .drawingGroup()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
