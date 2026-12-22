import SwiftUI
import MariaCore

// The routine's stage on the wrist: a slowly moving mesh of colours behind everything, and light around the frame of
// the display that carries the motion – it reaches further in as the goal comes closer, swells in with every inhale,
// flares in once a second in the last seconds and sends a band of light inward when a step begins, ends or comes
// back. Nothing pulses in the middle: the middle belongs to the time.

/// The colours of one moment of the routine.
struct RoutineLook {
    /// A new key per look – the mesh moves over to the new colours.
    let key: String
    /// 3 × 3 colours of the mesh, row by row from the top left.
    let mesh: [Color]
    /// The colours that travel around the frame.
    let glow: [Color]
    /// The fill of the big digits – light, so they stay legible on every mesh.
    let digits: [Color]

    static func h(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Color {
        Color(hue: hue - floor(hue), saturation: min(1, max(0, saturation)), brightness: min(1, max(0, brightness)))
    }

    /// Five hues: the mesh mixes them (darker corners, a brighter heart, so the light seems to come from inside), the
    /// frame runs through all of them with lighter tints in between.
    static func make(_ key: String, hues: [Double], saturation: Double = 0.8, brightness: Double = 0.5, digits: [Color]) -> RoutineLook {
        var c = hues
        while c.count < 5 { c.append((c.last ?? 0.6) + 0.07) }
        let s = saturation, b = brightness
        let mesh: [Color] = [
            h(c[0], s, b * 0.55), h(c[1], s, b * 0.85), h(c[2], s, b * 0.6),
            h(c[3], s * 0.9, b * 0.75), h(c[4], s * 0.75, b), h(c[0] + 0.04, s, b * 0.7),
            h(c[2] + 0.03, s, b * 0.4), h(c[3] - 0.03, s, b * 0.65), h(c[1] + 0.05, s, b * 0.35),
        ]
        let glow: [Color] = [
            h(c[0], min(1, s + 0.1), 1), h(c[1], min(1, s + 0.1), 1), h(c[1], 0.3, 1),
            h(c[2], min(1, s + 0.1), 1), h(c[3], min(1, s + 0.1), 1), h(c[3], 0.25, 1), h(c[4], min(1, s + 0.1), 1),
        ]
        return RoutineLook(key: key, mesh: mesh, glow: glow, digits: digits)
    }

    static var icyDigits: [Color] { [.white, h(0.53, 0.22, 1), h(0.6, 0.38, 1)] }
    static var warmDigits: [Color] { [.white, h(0.13, 0.35, 1), h(0.03, 0.5, 1)] }
    static func lightDigits(_ hue: Double) -> [Color] { [.white, h(hue, 0.18, 1), h(hue + 0.06, 0.32, 1)] }

    static var finished: RoutineLook {
        make("finished", hues: [0.08, 0.95, 0.12, 0.85, 0.75], saturation: 0.8, brightness: 0.55, digits: warmDigits)
    }

    /// The look of the step on screen – its own colours from the ready state on, so it begins in them.
    @MainActor
    static func of(_ model: WatchRoutineModel) -> RoutineLook {
        if model.isFinished || model.isWrappingUp { return finished }
        let step = model.step
        let key = "\(model.index)"
        // The last ten seconds before a goal: the cold turns warm.
        if model.isFinalSeconds {
            return make("\(key)-final", hues: [0.6, 0.9, 0.08, 0.55, 0.97], saturation: 0.9, brightness: 0.55, digits: warmDigits)
        }
        switch model.mode {
        case .timer:
            if step?.effect == .cold {
                return make(key, hues: [0.62, 0.53, 0.47, 0.72, 0.57], saturation: 0.85, brightness: 0.55, digits: icyDigits)
            }
            return make(key, hues: [0.66, 0.58, 0.48, 0.78, 0.6], saturation: 0.75, brightness: 0.5, digits: icyDigits)
        case .challenge:
            let stage = model.stage
            if stage.isOvertime {
                return make("\(key)-fire", hues: [0.0, 0.06, 0.12, 0.94, 0.03], saturation: 0.95, brightness: 0.6, digits: warmDigits)
            }
            // The plank's stages, in full colour – a new look every 10 seconds.
            let p = stage.primary.hue, q = stage.secondary.hue
            return make("\(key)-\(stage.tens)", hues: [p, p + 0.07, q, p - 0.09, q + 0.15],
                        saturation: max(0.7, stage.primary.saturation), brightness: 0.5 + 0.08 * min(1, stage.heat),
                        digits: lightDigits(p))
        case .breathing:
            switch model.block {
            case .retention?:
                return make("\(key)-hold", hues: [0.68, 0.75, 0.62, 0.82, 0.7], saturation: 0.8, brightness: 0.38, digits: lightDigits(0.72))
            case .recovery?:
                return make("\(key)-recover", hues: [0.42, 0.5, 0.36, 0.55, 0.46], saturation: 0.8, brightness: 0.5, digits: lightDigits(0.45))
            case .rest?:
                return make("\(key)-rest", hues: [0.55, 0.6, 0.5, 0.66, 0.58], saturation: 0.7, brightness: 0.45, digits: icyDigits)
            case .breaths?, nil:
                return make(key, hues: [0.5, 0.56, 0.45, 0.62, 0.52], saturation: 0.85, brightness: 0.52, digits: icyDigits)
            }
        case .prayer:
            return make(key, hues: [0.75, 0.1, 0.85, 0.08, 0.7], saturation: 0.6, brightness: 0.4, digits: lightDigits(0.12))
        case .audio:
            return make(key, hues: [0.9, 0.05, 0.83, 0.97, 0.75], saturation: 0.75, brightness: 0.48, digits: lightDigits(0.92))
        case .check:
            switch step?.effect {
            case .water?:
                return make(key, hues: [0.55, 0.5, 0.6, 0.47, 0.65], saturation: 0.8, brightness: 0.52, digits: icyDigits)
            case .teeth?:
                return make(key, hues: [0.45, 0.4, 0.5, 0.35, 0.55], saturation: 0.7, brightness: 0.5, digits: lightDigits(0.45))
            default:
                return make(key, hues: [0.08, 0.95, 0.75, 0.12, 0.85], saturation: 0.75, brightness: 0.5, digits: warmDigits)
            }
        }
    }
}

/// What the frame shows. The values change once a second or per phase; the motion in between is worked out from the
/// dates in the leaf view, so the screen above it observes whole seconds only.
struct RoutineGlow {
    /// Paused: everything holds still.
    var isFrozen = false
    /// Waiting (ready, paused, done): thin and slow.
    var isCalm = true
    /// 0 … 1 towards the goal at the last whole second.
    var progress: Double = 0
    /// While it runs: when the progress was 0 and how long 0 → 1 takes (smooth in between).
    var progressStart: Date?
    var progressLength: TimeInterval = 0
    /// A trace along the frame shows the progress.
    var showsProgress = false
    /// The last `finalSeconds` before this date flare inward once a second (the goal, the end of 3 … 2 … 1).
    var finalUntil: Date?
    var finalSeconds: TimeInterval = 10
    /// Wim Hof: the light reaches in with the inhale and recedes with the exhale.
    var breath: Breath?
    /// 0 … 1: the plank past its goal – thicker, hotter, faster.
    var heat: Double = 0
    var flash: WatchRoutineModel.Flash?

    struct Breath {
        let plan: WimHofPlan
        let block: WimHofBlock
        /// When the block began (nil while paused – then `frozen` seconds into it).
        let anchor: Date?
        let frozen: TimeInterval
    }
}

/// The mesh behind the run and the light around its frame – one leaf view with its own timeline (at most 10 frames a
/// second, still while paused, in Always-On, with Reduce Motion and when the app isn't in front).
struct RoutineStage: View {
    let look: RoutineLook
    let glow: RoutineGlow
    let dimmed: Bool
    let reduceMotion: Bool
    let isActive: Bool
    /// A page beside the step is on screen: the frame steps back.
    let quiet: Bool

    var body: some View {
        Group {
            if dimmed {
                // Always-On: no motion, a dark ground and a thin, still frame with the progress.
                ZStack {
                    Color.black
                    LinearGradient(colors: [look.mesh[4].opacity(0.3), .clear], startPoint: .top, endPoint: .bottom)
                    Canvas { context, size in
                        RoutineGlowRenderer.drawDimmed(&context, size: size, glow: glow, colors: look.glow)
                    }
                }
            } else {
                let moving = !reduceMotion && isActive && !glow.isFrozen
                TimelineView(.animation(minimumInterval: 0.1, paused: !moving)) { timeline in
                    let now: Date? = moving ? timeline.date : nil
                    ZStack {
                        MeshGradient(width: 3, height: 3, points: Self.points(now), colors: look.mesh)
                            .animation(.easeInOut(duration: 1.2), value: look.key)
                        // White words stay legible on the brightest part of the mesh.
                        Color.black.opacity(0.18)
                        Canvas { context, size in
                            RoutineGlowRenderer.draw(&context, size: size, glow: glow, colors: look.glow, now: now, quiet: quiet)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The mesh's inner points drift slowly (the corners stay put, the edge points slide along their edge).
    static func points(_ now: Date?) -> [SIMD2<Float>] {
        let t = now?.timeIntervalSinceReferenceDate ?? 0
        let moving = now != nil
        let a = moving ? Float(sin(t * 0.31)) * 0.14 : 0
        let b = moving ? Float(cos(t * 0.23)) * 0.12 : 0
        let c = moving ? Float(sin(t * 0.17 + 1.3)) * 0.1 : 0
        return [
            SIMD2<Float>(0, 0), SIMD2<Float>(0.5 + c, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, 0.5 - b), SIMD2<Float>(0.5 + a, 0.5 + b), SIMD2<Float>(1, 0.5 + a * 0.8),
            SIMD2<Float>(0, 1), SIMD2<Float>(0.5 - c, 1), SIMD2<Float>(1, 1),
        ]
    }
}

/// Draws the frame's light with a few stroked rounded rectangles in a conic gradient – wide and faint inside, narrow
/// and bright at the edge – instead of a blur.
enum RoutineGlowRenderer {
    /// The display's rounded corners, roughly (the screen itself clips the outside).
    static func cornerRadius(_ size: CGSize) -> CGFloat { min(size.width, size.height) * 0.2 }

    static func draw(_ context: inout GraphicsContext, size: CGSize, glow: RoutineGlow, colors: [Color], now: Date?, quiet: Bool) {
        guard size.width > 20, size.height > 20, let first = colors.first else { return }
        let rect = CGRect(origin: .zero, size: size)
        let unit = Double(min(size.width, size.height))
        let radius = cornerRadius(size)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let gradient = Gradient(colors: colors + [first])

        var progress = glow.progress
        if let start = glow.progressStart, let now, glow.progressLength > 0 {
            progress = min(1, max(0, now.timeIntervalSince(start) / glow.progressLength))
        }
        // How far the light reaches in (points).
        var depth: Double = unit * (glow.isCalm ? 0.07 : 0.085 + 0.08 * progress)
        if let breath = glow.breath {
            var seconds = breath.frozen
            if let anchor = breath.anchor, let now { seconds = now.timeIntervalSince(anchor) }
            let scale = WatchRoutineModel.breathScale(plan: breath.plan, block: breath.block, at: seconds)
            depth = unit * (0.05 + 0.15 * max(0, scale - 0.55) / 0.45)
        }
        depth += unit * 0.08 * glow.heat
        // 0 → 1 within each of the last seconds before the goal.
        var beat: Double?
        if let until = glow.finalUntil, let now {
            let left = until.timeIntervalSince(now)
            if left > 0, left <= glow.finalSeconds {
                beat = 1 - (left - left.rounded(.down))
                depth *= 1.2
            }
        }
        if quiet { depth *= 0.6 }
        let alpha: Double = quiet ? 0.7 : 1

        // The colours travel around the frame: slowly while waiting, faster while it runs, fast in the fire.
        let period: Double = glow.heat > 0 ? 6 : glow.isCalm ? 40 : 14
        var turn: Double = 0
        if let now { turn = (now.timeIntervalSinceReferenceDate / period).truncatingRemainder(dividingBy: 1) }
        let shading = GraphicsContext.Shading.conicGradient(gradient, center: center, angle: .radians(turn * 2 * Double.pi))

        let layers: [(share: Double, opacity: Double)] = [(1, 0.14), (0.68, 0.2), (0.42, 0.3), (0.22, 0.5)]
        for item in layers {
            let width = CGFloat(max(2, depth * item.share))
            var layer = context
            layer.opacity = item.opacity * alpha
            layer.stroke(frame(rect, inset: width / 2, radius: radius), with: shading, lineWidth: width)
        }
        let rimWidth = CGFloat(max(2.5, unit * 0.018))
        var rim = context
        rim.opacity = 0.95 * alpha
        rim.stroke(frame(rect, inset: rimWidth / 2, radius: radius), with: shading, lineWidth: rimWidth)

        if glow.showsProgress {
            drawProgress(&context, rect: rect, radius: radius, inset: rimWidth + 3, progress: progress, alpha: alpha)
        }
        // Once a second in the last seconds: a band of light moving inward.
        if let beat {
            band(context, rect: rect, radius: radius, travel: CGFloat(unit * 0.3 * beat), width: CGFloat(unit * 0.07 * (1 - beat) + 2),
                 opacity: 0.9 * (1 - beat) * alpha, shading: shading)
        }
        // A step begins, ends or comes back: one band from the frame inward, in its colour.
        if let flash = glow.flash, let now {
            let age = now.timeIntervalSince(flash.at)
            if age >= 0, age < 1.2 {
                let p = age / 1.2
                band(context, rect: rect, radius: radius, travel: CGFloat(unit * 0.42 * p), width: CGFloat(unit * 0.08 * (1 - p) + 2),
                     opacity: (1 - p) * alpha, shading: flashShading(flash.kind, fallback: shading, center: center))
            }
        }
    }

    /// Always-On: a thin still frame and the progress, nothing else.
    static func drawDimmed(_ context: inout GraphicsContext, size: CGSize, glow: RoutineGlow, colors: [Color]) {
        guard size.width > 20, size.height > 20, let first = colors.first else { return }
        let rect = CGRect(origin: .zero, size: size)
        let radius = cornerRadius(size)
        let shading = GraphicsContext.Shading.conicGradient(Gradient(colors: colors + [first]),
                                                             center: CGPoint(x: rect.midX, y: rect.midY))
        var rim = context
        rim.opacity = 0.45
        rim.stroke(frame(rect, inset: 1, radius: radius), with: shading, lineWidth: 2)
        if glow.showsProgress {
            drawProgress(&context, rect: rect, radius: radius, inset: 5, progress: glow.progress, alpha: 0.6)
        }
    }

    private static func drawProgress(_ context: inout GraphicsContext, rect: CGRect, radius: CGFloat, inset: CGFloat,
                                     progress: Double, alpha: Double) {
        let path = trace(rect, inset: inset, radius: radius)
        var track = context
        track.opacity = 0.22 * alpha
        track.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        guard progress > 0.002 else { return }
        var bar = context
        bar.opacity = alpha
        bar.stroke(path.trimmedPath(from: 0, to: min(1, progress)), with: .color(.white),
                   style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    private static func band(_ context: GraphicsContext, rect: CGRect, radius: CGFloat, travel: CGFloat, width: CGFloat,
                             opacity: Double, shading: GraphicsContext.Shading) {
        guard opacity > 0.01 else { return }
        var layer = context
        layer.opacity = opacity
        layer.stroke(frame(rect, inset: travel + width / 2, radius: radius), with: shading, lineWidth: width)
    }

    private static func flashShading(_ kind: WatchRoutineModel.Flash.Kind, fallback: GraphicsContext.Shading,
                                     center: CGPoint) -> GraphicsContext.Shading {
        let colors: [Color]
        switch kind {
        case .begin: return fallback
        case .done: colors = [.green, .mint, .white, .yellow, .green]
        case .skipped: colors = [.white, .gray, .white]
        case .back: colors = [.cyan, .white, .indigo, .cyan]
        }
        return .conicGradient(Gradient(colors: colors), center: center)
    }

    /// The frame `inset` points inside the screen's edge.
    static func frame(_ rect: CGRect, inset: CGFloat, radius: CGFloat) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        guard r.width > 1, r.height > 1 else { return Path() }
        return Path(roundedRect: r, cornerRadius: max(0, min(radius - inset, min(r.width, r.height) / 2)), style: .continuous)
    }

    /// The frame as a line from 12 o'clock, clockwise – for the progress.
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

/// The run's big number: as large as the space allows, heavy rounded digits with a gradient fill that roll on each
/// change. In Always-On the system counts the seconds itself (`live`), in plain white without motion.
struct HeroDigits: View {
    enum Live {
        /// Counting down to the range's end.
        case down(ClosedRange<Date>)
        /// Counting up from a date – with "+" past a goal.
        case up(Date, plus: Bool)
    }

    let text: String
    let fill: [Color]
    var countsDown = true
    var dimmed = false
    var live: Live? = nil
    /// What VoiceOver reads (the digits otherwise).
    var label: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            digits
                .font(.system(size: Self.fontSize(text, in: geo.size), weight: dimmed ? .semibold : .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label ?? text))
        .accessibilityAddTraits(.updatesFrequently)
    }

    @ViewBuilder
    private var digits: some View {
        if dimmed {
            liveText.foregroundStyle(.white)
        } else {
            Text(verbatim: text)
                .foregroundStyle(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: countsDown))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: text)
        }
    }

    private var liveText: Text {
        switch live {
        case .down(let range)?:
            return Text(timerInterval: range, countsDown: true)
        case .up(let start, let plus)?:
            return plus ? Text(verbatim: "+") + Text(start, style: .timer) : Text(start, style: .timer)
        case nil:
            return Text(verbatim: text)
        }
    }

    /// The largest size at which `text` fits: rounded heavy digits are about 0.64 em wide, a colon about a third.
    static func fontSize(_ text: String, in size: CGSize) -> CGFloat {
        var em: CGFloat = 0
        for c in text { em += c == ":" ? 0.34 : 0.64 }
        let byWidth = size.width / max(1.3, em)
        let byHeight = size.height / 1.12
        return max(16, min(byWidth, byHeight, 150))
    }
}
