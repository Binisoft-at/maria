import SwiftUI
import MariaCore

// The looks of the morning routine: a palette per effect, the plank's colour stages and fire, its dial,
// the timer ring and the strip of steps.

extension RoutineEffect {
    /// The sky behind a step.
    var palette: Palette {
        switch self {
        case .water: return .ocean
        case .cold: return .stillwater
        case .teeth: return .sage
        case .plank: return .ember
        case .wimHof: return .night
        case .prayer: return .dusk
        case .affirmation: return .ember
        case .other: return .forest
        }
    }
}

extension RoutineHSB {
    var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }
}

/// The plank's background: grey and still at the start, a little more colour every 10 seconds, a bigger change
/// every 30 seconds, a new look every fifth of the target – and past it, fire that grows.
struct ChallengeBackdrop: View {
    let elapsed: TimeInterval
    let target: TimeInterval
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let stage = ChallengeStage.at(elapsed, target: target)
        // The mesh and the fire drift slowly: 20 frames are smooth enough and leave the GPU room.
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !animated || reduceMotion || scenePhase != .active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                mesh(stage, time: t)
                    .id(stage.tens)
                    .transition(.opacity)
                glow(stage, time: t)
                if stage.fire > 0 {
                    FireView(intensity: stage.fire, time: t)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 1.8), value: stage.tens)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func mesh(_ stage: ChallengeStage, time: Double) -> some View {
        let a = stage.primary.color
        let b = stage.secondary.color
        // Still at first, livelier with every stage.
        let energy = 0.12 + 0.88 * min(1, stage.heat)
        let t = time * (0.08 + 0.32 * energy)
        let k = 0.04 + 0.14 * energy
        func p(_ x: Double, _ y: Double) -> SIMD2<Float> { SIMD2(Float(x), Float(y)) }
        let points: [SIMD2<Float>] = [
            p(0, 0), p(0.5 + k * sin(t * 0.9), 0), p(1, 0),
            p(0, 0.45 + k * cos(t * 0.7)), p(0.5 + 1.4 * k * sin(t), 0.5 + 1.2 * k * cos(t * 1.3)), p(1, 0.5 + k * sin(t * 0.8)),
            p(0, 1), p(0.5 + k * cos(t * 1.1), 1), p(1, 1),
        ]
        let colors: [Color] = [
            b.mix(with: .black, by: 0.35), a.mix(with: b, by: 0.55), b.mix(with: .black, by: 0.25),
            a.mix(with: b, by: 0.3), a, a.mix(with: b, by: 0.4),
            b, a.mix(with: b, by: 0.2), b.mix(with: .black, by: 0.15),
        ]
        return MeshGradient(width: 3, height: 3, points: points, colors: colors, smoothsColors: true)
    }

    private func glow(_ stage: ChallengeStage, time: Double) -> some View {
        let heat = min(1, stage.heat)
        let pulse = 0.85 + 0.15 * sin(time * (1.2 + 1.6 * heat))
        return RadialGradient(
            colors: [stage.primary.color.opacity((0.08 + 0.42 * heat) * pulse), .clear],
            center: UnitPoint(x: 0.5, y: 1.05), startRadius: 10, endRadius: 520
        )
        .blendMode(.screen)
    }
}

/// Flames rising from the bottom edge – embers and tongues of fire, more and higher with `intensity`.
///
/// One blur for all flames (they are drawn into one layer, blurred once) and a gradient for the glowing bed – a
/// blur per shape cost an offscreen pass for each of up to 110 flames, 30 times a second.
struct FireView: View {
    /// 0 … 1.
    let intensity: Double
    let time: Double

    var body: some View {
        Canvas { context, size in
            let fire = max(0, min(1, intensity))
            let fract: (Double) -> Double = { $0 - $0.rounded(.down) }
            let height = size.height * (0.22 + 0.42 * fire)
            context.blendMode = .plusLighter
            // The hot bed along the bottom: an ellipse whose gradient fades to nothing (soft without a blur).
            var bed = context
            let bedRadius = size.width * 0.7
            bed.translateBy(x: size.width / 2, y: size.height)
            bed.scaleBy(x: 1, y: max(0.05, (height * 0.65) / (size.width * 1.4)))
            let bedColor = Color(hue: 0.05, saturation: 0.95, brightness: 1).opacity(0.3 + 0.35 * fire)
            bed.fill(Path(ellipseIn: CGRect(x: -bedRadius, y: -bedRadius, width: bedRadius * 2, height: bedRadius * 2)),
                     with: .radialGradient(Gradient(colors: [bedColor, bedColor.opacity(0)]), center: .zero, startRadius: 0, endRadius: bedRadius))
            // Tongues of fire – drawn into one layer that is blurred once.
            var flames = context
            flames.addFilter(.blur(radius: 10 + 8 * fire))
            let count = Int(18 + 32 * fire)
            flames.drawLayer { layer in
                for i in 0..<count {
                    let seed = Double(i) + 1
                    let r1 = fract(sin(seed * 12.9898) * 43_758.5453)
                    let r2 = fract(sin(seed * 78.233) * 12_345.6789)
                    let r3 = fract(sin(seed * 37.719) * 24_634.6345)
                    let life = fract(time * (0.22 + 0.42 * r2) + r3)
                    let sway = sin(time * (1.4 + r1 * 1.6) + seed) * 16 * life
                    let x = size.width * (r1 * 1.1 - 0.05) + sway
                    let y = size.height - life * height * (0.55 + 0.65 * r2)
                    let radius = (14 + 34 * fire) * (1 - life * 0.8) * (0.55 + 0.75 * r3)
                    let color = Color(hue: 0.13 - 0.12 * life, saturation: 0.9 + 0.1 * life, brightness: 1)
                    layer.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius * 1.5, width: radius * 2, height: radius * 3)),
                               with: .color(color.opacity(0.75 * (1 - life))))
                }
            }
            // Sparks.
            let sparks = Int(10 + 40 * fire)
            for i in 0..<sparks {
                let seed = Double(i) + 101
                let r1 = fract(sin(seed * 12.9898) * 43_758.5453)
                let r2 = fract(sin(seed * 78.233) * 12_345.6789)
                let life = fract(time * (0.35 + 0.4 * r2) + r1)
                let x = size.width * r1 + sin(time * 3 + seed) * 22 * life
                let y = size.height - life * height * 1.6
                let r = 1.5 + 2 * (1 - life)
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(Color(hue: 0.11, saturation: 0.7, brightness: 1).opacity(0.9 * (1 - life))))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A dial of 10-second ticks: one lights up every 10 seconds, every third is longer (30 s). Past the target a
/// second lap glows in fire colours.
struct ChallengeDial: View {
    let elapsed: TimeInterval
    let target: TimeInterval
    var size: CGFloat = 270

    var body: some View {
        let segments = max(6, min(120, Int((target / 10).rounded())))
        let lit = Int(elapsed / 10)
        let overtime = max(0, Int((elapsed - target) / 10))
        let isOvertime = elapsed >= target
        let partial = (elapsed.truncatingRemainder(dividingBy: 10)) / 10
        ZStack {
            ForEach(0..<segments, id: \.self) { i in
                let isHalf = (i + 1) % 3 == 0
                let glows = isOvertime && i < overtime
                Capsule()
                    .fill(tickColor(i, lit: lit, overtime: overtime, isOvertime: isOvertime, segments: segments, partial: partial))
                    .frame(width: isHalf ? 4.5 : 3, height: isHalf ? 20 : 12)
                    // Only the ticks of the fire lap glow – no shadow pass for the others.
                    .shadow(color: glows ? Color.orange.opacity(0.9) : .clear, radius: glows ? 5 : 0)
                    .offset(y: -size / 2 + 14)
                    .rotationEffect(.degrees(Double(i) / Double(segments) * 360))
            }
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.6), value: lit)
        .accessibilityHidden(true)
    }

    private func tickColor(_ i: Int, lit: Int, overtime: Int, isOvertime: Bool, segments: Int, partial: Double) -> Color {
        if isOvertime {
            if i < overtime { return Color(hue: 0.1 - 0.08 * Double(i) / Double(segments), saturation: 0.9, brightness: 1) }
            if i == overtime { return Color.orange.opacity(0.35 + 0.6 * partial) }
            return .white.opacity(0.85)
        }
        if i < lit { return .white }
        if i == lit { return .white.opacity(0.2 + 0.5 * partial) }
        return .white.opacity(0.16)
    }
}

/// Countdown ring of a timer; past the target (without auto-finish) it shows the time on top.
struct RoutineTimerRing: View {
    let elapsed: TimeInterval
    let target: TimeInterval
    var tint: Color
    var size: CGFloat = 260

    var body: some View {
        let progress = min(1, elapsed / max(1, target))
        let isOver = elapsed >= target
        // `elapsed` changes once a second: the ring glides from one second to the next.
        ZStack {
            Circle()
                .stroke(.white.opacity(0.14), lineWidth: 12)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    AngularGradient(colors: [tint.opacity(0.55), .white], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.01, progress))),
                    style: StrokeStyle(lineWidth: 12, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(0.6), radius: 12)
                .animation(.linear(duration: 1), value: progress)
            VStack(spacing: 4) {
                if isOver {
                    Text(verbatim: "+" + TimeCode.clock(elapsed - target))
                        .sessionTimer(64, weight: .light, maxScale: 1.15)
                        .contentTransition(.numericText())
                    Text(verbatim: tr("past the goal", "über dem Ziel"))
                        .font(.subheadline)
                        .opacity(0.75)
                } else {
                    Text(verbatim: TimeCode.clock((target - elapsed).rounded(.up)))
                        .sessionTimer(72, weight: .thin, maxScale: 1.15)
                        .contentTransition(.numericText(countsDown: true))
                    Text(verbatim: tr("of \(TimeCode.clock(target))", "von \(TimeCode.clock(target))"))
                        .font(.subheadline)
                        .opacity(0.7)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 24)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .combine)
    }
}

/// The steps of the routine as a row of capsules: done, skipped, the current one filling up, the ones to come.
struct RoutineStepStrip: View {
    let steps: [RoutineStep]
    let currentIndex: Int
    let statuses: [RoutineStepResult.Status?]
    let progress: Double?

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                VStack(spacing: 6) {
                    Image(systemName: step.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .opacity(i == currentIndex ? 1 : (i < currentIndex ? 0.7 : 0.4))
                        .frame(height: 14)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(background(i)))
                            if i == currentIndex {
                                Capsule()
                                    .fill(.white)
                                    .frame(width: max(5, geo.size.width * (progress ?? 0.12)))
                                    .animation(.linear(duration: 1), value: progress)
                            }
                        }
                    }
                    .frame(height: 4)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: label(step, index: i)))
            }
        }
    }

    private func background(_ i: Int) -> Double {
        switch statuses.indices.contains(i) ? statuses[i] : nil {
        case .done?: return 0.95
        case .skipped?: return 0.3
        case nil: return i == currentIndex ? 0.25 : 0.14
        }
    }

    private func label(_ step: RoutineStep, index i: Int) -> String {
        let state: String
        switch statuses.indices.contains(i) ? statuses[i] : nil {
        case .done?: state = tr("done", "erledigt")
        case .skipped?: state = tr("skipped", "übersprungen")
        case nil: state = i == currentIndex ? tr("now", "jetzt") : tr("to come", "kommt noch")
        }
        return "\(step.displayTitle), \(state)"
    }
}

/// A slow glow around a step's symbol while you tick it off.
struct RoutinePulse: View {
    let symbol: String
    var tint: Color
    var size: CGFloat = 190
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // A five-second swell: 15 frames are plenty. Still with Reduce Motion and in the background.
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !animated || reduceMotion || scenePhase != .active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = 0.9 + 0.08 * sin(t * 2 * .pi / 5)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [tint.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: size * 0.6))
                    .scaleEffect(pulse * 1.12)
                Circle()
                    .fill(.white.opacity(0.1))
                    .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1.2))
                    .scaleEffect(pulse * 0.78)
                Image(systemName: symbol)
                    .font(.system(size: size * 0.3, weight: .light))
                    .symbolRenderingMode(.hierarchical)
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}
