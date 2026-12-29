import SwiftUI
import MariaCore

// The looks of the morning routine: a palette per effect (editor), the sky and the glow along the screen's edge
// while it runs, the plank's fire and the strip of steps.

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


// MARK: - The sky and the edge glow

/// Everything behind a running step: the step's colours drifting as a mesh, a veil that keeps the clock and the
/// controls readable, the plank's fire past its goal – and the glow along the screen's edge that carries all motion.
/// Nothing moves in the middle: the clock is the centre.
struct RoutineSky: View {
    let model: RoutineRunModel

    var body: some View {
        let palette = Self.palette(of: model)
        ZStack {
            // Screenshot runs draw it still: the CI simulator renders without a GPU and falls far behind a moving mesh.
            VividBackdrop(palette: palette, animated: !model.isPaused && model.phase == .running && !MariaStore.isScreenshotRun,
                          energy: model.phase == .finished ? 0.35 : 0.6)
                .id(palette)
                .transition(.opacity)
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.42), location: 0),
                    .init(color: .black.opacity(0.14), location: 0.3),
                    .init(color: .black.opacity(0.2), location: 0.62),
                    .init(color: .black.opacity(0.58), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            if model.phase == .running {
                RoutineFireLeaf(model: model)
                RoutineGlowLeaf(model: model, palette: palette)
                    .id(palette)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 1.1), value: palette)
        .accessibilityHidden(true)
    }

    /// The step's colour world; sunrise for the summary.
    static func palette(of model: RoutineRunModel) -> VividPalette {
        if model.phase == .finished { return .sunrise }
        return model.currentStep?.vividPalette ?? .sunrise
    }
}

/// Past the plank's goal, fire rises from the bottom edge – a band at the bottom only, at 20 frames a second.
private struct RoutineFireLeaf: View {
    let model: RoutineRunModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let burning = model.stepState == .running && model.currentStep?.kind == .challenge
        let fire = burning ? ChallengeStage.at(model.stepElapsed, target: Double(model.target)).fire : 0
        if fire > 0 && !reduceMotion {
            GeometryReader { geo in
                TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: model.isPaused || scenePhase != .active)) { context in
                    FireView(intensity: fire, time: context.date.timeIntervalSinceReferenceDate)
                }
                .frame(height: geo.size.height * 0.34)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .ignoresSafeArea()
            .transition(.opacity)
        }
    }
}

/// The edge glow of the current moment, in its own 30 fps timeline. It is the step's clock: it fills clockwise from
/// 12 o'clock towards what the step should take (its goal) or is expected to take (your usual time, else the estimate
/// – `RoutineRunModel.timeMeasure`), and runs a second lap past a goal. On top it swells with each breath, flares once
/// a second in the last ten seconds and once more when a step is done. With Reduce Motion it is drawn still and
/// still shows the time (redrawn once a second).
struct RoutineGlowLeaf: View {
    let model: RoutineRunModel
    let palette: VividPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        let still = reduceMotion || model.isPaused || scenePhase != .active || luminanceReduced || MariaStore.isScreenshotRun
        if still {
            glow(at: Date(), seconds: model.stepElapsed, smooth: false)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
                glow(at: context.date, seconds: model.stepSeconds(at: context.date), smooth: true)
            }
        }
    }

    private func glow(at date: Date, seconds: TimeInterval, smooth: Bool) -> some View {
        let level = Self.level(model, at: date, seconds: seconds, smooth: smooth)
        let ring = model.timeMeasure.map { RoutineTimeRing.at($0, elapsed: model.ringSeconds(at: date, smooth: smooth)) }
        return MariaEdgeGlow(palette: palette, reach: level.reach, intensity: level.intensity, ring: ring,
                             cornerRadius: Self.cornerRadius, layers: Self.layers)
    }

    /// The display's corner radius – the glow follows the screen's own edge.
    @MainActor static var cornerRadius: CGFloat {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad ? 22 : 54
        #else
        return 14
        #endif
    }

    static var layers: Int { 14 }

    /// How far in the glow reaches (0 … 1) and how bright it is.
    @MainActor
    static func level(_ model: RoutineRunModel, at date: Date, seconds: TimeInterval, smooth: Bool) -> (reach: Double, intensity: Double) {
        guard model.phase == .running, let step = model.currentStep else { return (0.1, 0.7) }
        let t = date.timeIntervalSinceReferenceDate
        var progress = 0.0
        var swell = 0.0
        var flare = 0.0
        var intensity = 0.85
        switch model.stepState {
        case .ready:
            progress = model.stepProgress ?? 0
            swell = smooth ? 0.05 * (1 + sin(t * 2 * .pi / 6)) : 0
            intensity = 0.7
        case .countdown:
            // 3 · 2 · 1: a flare inward with each number.
            if smooth, let left = model.countdownLeft(at: date) {
                let within = left - left.rounded(.down)
                flare = max(0, (within - 0.5) / 0.5)
            } else {
                flare = 0.3
            }
            intensity = 0.95
        case .done:
            progress = 1
            if smooth, let at = model.doneMoment?.at {
                flare = max(0, 1 - date.timeIntervalSince(at) / 1.4)
            } else {
                flare = 0.4
            }
            intensity = 1
        case .running:
            switch step.kind {
            case .timer, .challenge:
                let target = Double(max(1, model.target))
                progress = min(1, seconds / target)
                let left = target - seconds
                if left > 0 && left <= Double(RoutineCountdown.finalStretch) {
                    // The last ten seconds: a flare once a second, on the second.
                    let within = seconds - seconds.rounded(.down)
                    flare = smooth ? max(0, 1 - within * 2.2) : 0.5
                    intensity = 1
                } else if left <= 0 {
                    // Past the goal it burns: a quicker throb.
                    swell = smooth ? 0.16 + 0.12 * sin(t * 2 * .pi / 1.6) : 0.2
                    intensity = 1
                }
            case .breathing:
                progress = model.stepProgress ?? 0
                swell = smooth ? breathSwell(model, at: date, t: t) : 0.3
                if case .retention? = model.currentBlock { intensity = 0.6 }
            case .check, .prayer, .audio:
                progress = model.stepProgress ?? 0
                swell = smooth ? 0.07 * (1 + sin(t * 2 * .pi / 7)) : 0
            }
        }
        // The time shows as the fill along the frame; a finished step still reaches in a little further.
        let reach = 0.1 + 0.08 * progress + 0.42 * swell + 0.32 * flare
        return (min(1, reach), intensity)
    }

    /// In with the breath, out with the breath.
    @MainActor
    private static func breathSwell(_ model: RoutineRunModel, at date: Date, t: TimeInterval) -> Double {
        switch model.currentBlock {
        case .breaths?:
            guard let breath = model.wimHofBreath(at: date) else { return 0.08 }
            return 0.85 * max(0, min(1, (breath.scale - 0.55) / 0.45))
        case .retention?:
            // Holding: almost still – a very slow throb.
            return 0.05 + 0.03 * sin(t * 2 * .pi / 8)
        case .recovery?:
            let scale = recoveryScale(elapsed: model.blockSeconds(at: date), duration: model.blockDuration ?? 20)
            return 0.85 * max(0, min(1, (scale - 0.55) / 0.45))
        case .rest?:
            return 0.2 + 0.12 * sin(t * 2 * .pi / 5)
        case nil:
            return 0
        }
    }

    /// The recovery breath: in for 2.5 s, held, let go for 2.5 s (0.55 … 1).
    static func recoveryScale(elapsed: TimeInterval, duration: TimeInterval) -> Double {
        let breath = WimHofPlan.recoveryBreath
        if elapsed < breath { return 0.55 + 0.45 * elapsed / breath }
        if elapsed > duration - breath { return 1 - 0.45 * min(1, (elapsed - (duration - breath)) / breath) }
        return 1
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

// MARK: - The strip of steps

/// The steps of the routine as a row of colour bars: each done step glows in its own colours, the current one fills
/// up, skipped ones are faint, the ones to come wait in white. A finished step (or one left half-way) can be tapped
/// to go back to it.
struct RoutineStepStrip: View {
    let steps: [RoutineStep]
    let currentIndex: Int
    let statuses: [RoutineStepResult.Status?]
    let progress: Double?
    var canJump: (Int) -> Bool = { _ in false }
    var onJump: (Int) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                let jumps = canJump(i)
                Button {
                    onJump(i)
                } label: {
                    item(step, index: i)
                }
                .buttonStyle(.plain)
                .disabled(!jumps)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: label(step, index: i)))
                .accessibilityHint(jumps ? Text(verbatim: tr("Goes back to this step", "Geht zu diesem Schritt zurück")) : Text(verbatim: ""))
            }
        }
    }

    private func item(_ step: RoutineStep, index i: Int) -> some View {
        let palette = step.vividPalette
        let status = statuses.indices.contains(i) ? statuses[i] : nil
        let isCurrent = i == currentIndex
        return VStack(spacing: 6) {
            Image(systemName: step.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isCurrent || status == .done ? AnyShapeStyle(palette.ribbon) : AnyShapeStyle(Color.white))
                .opacity(isCurrent ? 1 : (status == nil ? 0.45 : 0.85))
                .frame(height: 14)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(status == nil ? (isCurrent ? 0.22 : 0.14) : 0.08))
                    switch status {
                    case .done?:
                        Capsule().fill(palette.ribbon)
                    case .skipped?:
                        Capsule().fill(palette.ribbon).opacity(0.3)
                    case nil:
                        if isCurrent {
                            Capsule()
                                .fill(palette.ribbon)
                                .frame(width: max(6, geo.size.width * (progress ?? 0.12)))
                                .animation(.linear(duration: 1), value: progress)
                        }
                    }
                }
            }
            .frame(height: isCurrent ? 6 : 4)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 30)
        .contentShape(Rectangle())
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
