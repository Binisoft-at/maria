import SwiftUI
import MariaCore

// The middle of the routine screen: the step's name on top, the clock as big as the width allows in the centre,
// and under it what belongs to the moment – a timer's lengths, the breath, the record, "Start over" after going
// back, and when a step is done: "Done!", its result and what comes next. No circles, no orbs: everything that
// moves lives in the glow along the screen's edge.
//
// Performance: these views read whole seconds from the model; the breath count has its own slow timeline.

struct RoutineStage: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        let palette = step.vividPalette
        VStack(spacing: 12) {
            RoutineStepHeader(model: model, step: step, palette: palette)
            content(palette)
                .frame(maxHeight: .infinity)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.35), value: Self.phaseKey(model.stepState))
        .id(step.id)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
    }

    @ViewBuilder
    private func content(_ palette: VividPalette) -> some View {
        switch model.stepState {
        case .ready:
            RoutineReadyStage(model: model, step: step, palette: palette)
        case .countdown(let value):
            RoutineCountdownStage(model: model, step: step, palette: palette, value: value)
        case .running:
            RoutineRunningStage(model: model, step: step, palette: palette)
        case .done:
            RoutineDoneStage(model: model, step: step, palette: palette)
        }
    }

    static func phaseKey(_ state: RoutineRunModel.StepState) -> Int {
        switch state {
        case .ready: return 0
        case .countdown: return 1
        case .running: return 2
        case .done: return 3
        }
    }
}

// MARK: - Header

/// "Step 3 of 7 · Running" and the step's name – where you are, always readable.
private struct RoutineStepHeader: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                if model.steps.count > 1 {
                    Text(verbatim: tr("Step \(model.index + 1) of \(model.steps.count)", "Schritt \(model.index + 1) von \(model.steps.count)"))
                        .eyebrowStyle()
                        .opacity(0.8)
                }
                phaseChip
            }
            HStack(spacing: 10) {
                Image(systemName: step.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.ribbon)
                    .accessibilityHidden(true)
                Text(verbatim: step.displayTitle)
                    .sessionDisplay(30, relativeTo: .largeTitle, maxScale: 1.3)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    private var phaseChip: some View {
        let chip = Self.phase(model)
        return Label { Text(verbatim: chip.text) } icon: { Image(systemName: chip.symbol) }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(chip.strong ? .regular.tint(palette.accent.opacity(0.55)) : .clear, in: .capsule)
            .contentTransition(.opacity)
            .animation(.snappy, value: chip.text)
    }

    /// Ready · Back to it · Get ready · Running · Paused · Done.
    static func phase(_ model: RoutineRunModel) -> (text: String, symbol: String, strong: Bool) {
        if model.isPaused { return (tr("Paused", "Pausiert"), "pause.fill", true) }
        switch model.stepState {
        case .ready:
            if model.resumePoint != nil { return (tr("Back to it", "Zurück dabei"), "arrow.uturn.backward", true) }
            if model.isRevisit { return (tr("Once more", "Noch einmal"), "arrow.counterclockwise", true) }
            return (tr("Ready", "Bereit"), "flag.fill", false)
        case .countdown:
            return (tr("Get ready", "Gleich geht’s los"), "timer", true)
        case .running:
            return (tr("Running", "Läuft"), "play.fill", true)
        case .done:
            return (tr("Done", "Erledigt"), "checkmark", true)
        }
    }
}

// MARK: - Clock texts

enum RoutineClockText {
    /// A timer: the time left – past its goal (when it doesn't end by itself) "+0:12".
    static func timer(elapsed: TimeInterval, target: Int) -> String {
        let left = Double(target) - elapsed
        return left > 0 ? TimeCode.clock(left.rounded(.up)) : "+" + TimeCode.clock(-left)
    }

    /// A challenge: the time to the goal, then the whole time held.
    static func challenge(elapsed: TimeInterval, target: Int) -> String {
        let left = Double(target) - elapsed
        return left > 0 ? TimeCode.clock(left.rounded(.up)) : TimeCode.clock(elapsed)
    }

    /// The same length with zeros – the clock keeps its size while it counts.
    static func template(_ seconds: TimeInterval, extra: Int = 0) -> String {
        String(repeating: "0", count: TimeCode.clock(seconds).count + extra)
    }
}

// MARK: - Ready

/// Before a step starts – the next step of a morning, after a pause in the countdown, or back at a step: what it
/// is, how long, and – back at it – where it was left.
private struct RoutineReadyStage: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette

    var body: some View {
        VStack(spacing: 14) {
            hero
            details
            if model.resumePoint != nil {
                HStack(spacing: 10) {
                    SessionCapsuleButton(title: tr("Start over", "Von vorn"), symbol: "arrow.counterclockwise") {
                        model.restartStep()
                    }
                    if let earlier = model.result(at: model.index), earlier.isDone {
                        MetaPill(text: tr("Was \(TimeCode.clock(earlier.seconds))", "War \(TimeCode.clock(earlier.seconds))"), symbol: "checkmark")
                    }
                }
            }
            if !step.note.isEmpty {
                Text(verbatim: step.note)
                    .font(.body)
                    .italic()
                    .multilineTextAlignment(.center)
                    .opacity(0.82)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var hero: some View {
        let resume = model.resumePoint
        switch step.kind {
        case .timer:
            let text = resume.map { RoutineClockText.timer(elapsed: $0, target: model.target) } ?? TimeCode.clock(Double(model.chosenTarget))
            SessionHeroDigits(text: text, template: RoutineClockText.template(Double(model.target)), colors: palette.digits,
                              glow: palette.accent, accessibilityText: tr("\(text) left", "noch \(text)"))
        case .challenge:
            let text = resume.map { RoutineClockText.challenge(elapsed: $0, target: model.target) } ?? TimeCode.clock(Double(step.seconds))
            SessionHeroDigits(text: text, template: RoutineClockText.template(Double(step.seconds)), colors: palette.digits,
                              glow: palette.accent, accessibilityText: tr("Goal \(TimeCode.clock(Double(step.seconds)))", "Ziel \(TimeCode.clock(Double(step.seconds)))"))
        case .breathing:
            let o = step.breathing
            SessionHeroDigits(text: "\(o.rounds)×\(o.breaths)", colors: palette.digits, glow: palette.accent,
                              accessibilityText: tr("\(o.rounds) rounds of \(o.breaths) breaths", "\(o.rounds) Runden à \(o.breaths) Atemzüge"))
        case .check:
            let text = TimeCode.clock(resume ?? 0)
            SessionHeroDigits(text: text, template: "00:00", colors: palette.digits, glow: palette.accent, countsDown: false)
        case .prayer, .audio:
            let seconds = step.kind == .prayer ? step.prayer.totalSeconds : step.estimatedSeconds
            if seconds >= 1 {
                SessionHeroDigits(text: TimeCode.clock(seconds), colors: palette.digits, glow: palette.accent,
                                  accessibilityText: tr("About \(TimeCode.minutes(seconds))", "Etwa \(TimeCode.minutes(seconds))"))
                    .opacity(0.9)
            } else {
                Image(systemName: step.kind == .prayer ? step.prayer.mode.symbol : "waveform")
                    .font(.system(size: 88, weight: .semibold))
                    .foregroundStyle(palette.ribbon)
                    .frame(maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var details: some View {
        switch step.kind {
        case .timer:
            VStack(spacing: 12) {
                RoutineTimerChoices(model: model, step: step)
                Label {
                    Text(verbatim: step.autoFinish
                         ? tr("Ends by itself. The screen stays on and you hear the time left.", "Endet von selbst. Der Bildschirm bleibt an, du hörst die Restzeit.")
                         : tr("Keeps counting past the goal until you tap Done.", "Läuft nach dem Ziel weiter, bis du auf Erledigt tippst."))
                } icon: { Image(systemName: step.autoFinish ? "speaker.wave.2.fill" : "infinity") }
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
            }
        case .challenge:
            VStack(spacing: 10) {
                Label {
                    Text(verbatim: tr("Goal · the clock keeps running past it. You hear the time left.", "Ziel · die Uhr läuft danach weiter. Du hörst die Restzeit."))
                } icon: { Image(systemName: "flag.checkered") }
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
                if model.records.plank > 0 && step.effect == .plank {
                    MetaPill(text: tr("Best \(TimeCode.clock(model.records.plank))", "Rekord \(TimeCode.clock(model.records.plank))"), symbol: "trophy.fill")
                }
            }
        case .breathing:
            let o = step.breathing
            VStack(spacing: 8) {
                Text(verbatim: tr("\(o.rounds) rounds · \(o.breaths) breaths · \(WimHofOptions.paceTitle(o.secondsPerBreath))",
                                  "\(o.rounds) Runden · \(o.breaths) Atemzüge · \(WimHofOptions.paceTitle(o.secondsPerBreath))"))
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .opacity(0.9)
                Label {
                    Text(verbatim: tr("Sit or lie down – never in water or while driving. If you feel dizzy or unwell, stop and breathe normally.",
                                      "Im Sitzen oder Liegen – nie im Wasser oder am Steuer. Wird dir schwindelig oder unwohl: aufhören und normal atmen."))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: { Image(systemName: "exclamationmark.shield") }
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
            }
        case .prayer:
            VStack(spacing: 8) {
                Label { Text(verbatim: step.prayer.mode.title) } icon: { Image(systemName: step.prayer.mode.symbol) }
                    .font(.headline)
                Text(verbatim: tr("\(step.prayer.parts.count) parts · about \(TimeCode.minutes(step.prayer.totalSeconds))",
                                  "\(step.prayer.parts.count) Teile · ca. \(TimeCode.minutes(step.prayer.totalSeconds))"))
                    .font(.subheadline)
                    .opacity(0.8)
                if let first = step.prayer.parts.first, !first.posture.isEmpty {
                    MetaPill(text: first.posture, symbol: "figure.stand")
                }
            }
        case .audio:
            VStack(spacing: 8) {
                Text(verbatim: RoutineAudioPanel.summary(step.affirmations))
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .opacity(0.9)
                if step.music.isOn {
                    MetaPill(text: step.music.displayTitle, symbol: "music.note")
                        .lineLimit(1)
                }
            }
        case .check:
            Text(verbatim: tr("Maria keeps the time – tap Done when you’re finished.", "Maria misst die Zeit – tipp auf Erledigt, wenn du fertig bist."))
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .opacity(0.8)
        }
    }
}

/// The quick lengths of a timer – in one row, or wrapped at large text sizes.
struct RoutineTimerChoices: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        let choices = Array(Set(step.quickSeconds + [step.seconds])).filter { $0 > 0 }.sorted()
        if choices.count > 1 && model.resumePoint == nil {
            GlassEffectContainer(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { chips(choices) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 10)], spacing: 10) { chips(choices) }
                }
            }
        }
    }

    @ViewBuilder
    private func chips(_ choices: [Int]) -> some View {
        ForEach(choices, id: \.self) { seconds in
            FilterChip(title: TimeCode.short(Double(seconds)), symbol: nil, isOn: model.chosenTarget == seconds,
                       tint: step.vividPalette.accent, vivid: true) {
                model.selectTarget(seconds)
            }
        }
    }
}

// MARK: - Countdown

/// 3 · 2 · 1 – as big as the clock will be. A tap starts at once.
private struct RoutineCountdownStage: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette
    let value: Int

    var body: some View {
        VStack(spacing: 12) {
            Text(verbatim: tr("Get ready", "Bereit machen"))
                .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                .opacity(0.85)
            Button {
                model.skipCountdown()
            } label: {
                SessionHeroDigits(text: "\(value)", template: "00", colors: palette.digits, glow: palette.accent)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: tr("Get ready, \(value)", "Bereit machen, \(value)")))
            .accessibilityHint(Text(verbatim: tr("Starts now", "Startet sofort")))
            // The length can still change while counting down.
            if step.kind == .timer {
                RoutineTimerChoices(model: model, step: step)
            }
        }
    }
}

// MARK: - Running

private struct RoutineRunningStage: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette

    var body: some View {
        switch step.kind {
        case .check:
            VStack(spacing: 12) {
                SessionHeroDigits(text: TimeCode.clock(model.stepElapsed), template: "00:00", colors: palette.digits,
                                  glow: palette.accent, countsDown: false)
                Text(verbatim: tr("Maria keeps the time – tap Done when you’re finished.", "Maria misst die Zeit – tipp auf Erledigt, wenn du fertig bist."))
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .opacity(0.8)
            }
        case .timer:
            RoutineTimedStage(model: model, step: step, palette: palette, isChallenge: false)
        case .challenge:
            RoutineTimedStage(model: model, step: step, palette: palette, isChallenge: true)
        case .breathing:
            RoutineBreathingStage(model: model, step: step, palette: palette)
        case .prayer:
            RoutinePrayerPanel(model: model, step: step, palette: palette)
        case .audio:
            RoutineAudioPanel(model: model, step: step, palette: palette)
        }
    }
}

/// A timer (the cold shower) or a challenge (the plank): the time left as big as it gets – warm in the last ten
/// seconds – and past a challenge's goal the whole time held, in fire.
private struct RoutineTimedStage: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette
    let isChallenge: Bool

    var body: some View {
        let elapsed = model.stepElapsed
        let target = model.target
        let left = Double(target) - elapsed
        let past = left <= 0
        let lastSeconds = model.isFinalStretch
        let text = isChallenge ? RoutineClockText.challenge(elapsed: elapsed, target: target) : RoutineClockText.timer(elapsed: elapsed, target: target)
        let colors = lastSeconds ? VividPalette.hotDigits : (past ? palette.doneDigits : palette.digits)
        let spoken = past
            ? (isChallenge ? tr("\(TimeCode.clock(elapsed)) held", "\(TimeCode.clock(elapsed)) gehalten") : tr("\(TimeCode.clock(-left)) past the goal", "\(TimeCode.clock(-left)) über dem Ziel"))
            : tr("\(TimeCode.clock(left.rounded(.up))) left", "noch \(TimeCode.clock(left.rounded(.up)))")
        VStack(spacing: 10) {
            if isChallenge {
                let stage = ChallengeStage.at(elapsed, target: Double(target))
                Text(verbatim: stage.headline)
                    .sessionDisplay(stage.isOvertime ? 28 : 24, relativeTo: .title2, maxScale: 1.3)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .id(stage.headline)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .animation(.spring(duration: 0.5), value: stage.headline)
            }
            SessionHeroDigits(text: text,
                              template: RoutineClockText.template(max(Double(target), elapsed), extra: past && !isChallenge ? 1 : 0),
                              colors: colors, glow: lastSeconds ? Color(hex: 0xFF8A5B) : palette.accent,
                              countsDown: !past, accessibilityText: spoken)
                .scaleEffect(lastSeconds ? 1.04 : 1)
                .animation(.snappy, value: lastSeconds)
            footer(elapsed: elapsed, target: target, past: past)
        }
    }

    @ViewBuilder
    private func footer(elapsed: TimeInterval, target: Int, past: Bool) -> some View {
        HStack(spacing: 8) {
            if past {
                if isChallenge {
                    MetaPill(text: "+" + TimeCode.clock(elapsed - Double(target)), symbol: "flame.fill")
                } else {
                    MetaPill(text: tr("past the goal", "über dem Ziel"), symbol: "flag.checkered")
                }
            } else {
                Text(verbatim: tr("of \(TimeCode.clock(Double(target)))", "von \(TimeCode.clock(Double(target)))"))
                    .font(.subheadline.weight(.medium))
                    .opacity(0.8)
            }
            if isChallenge && step.effect == .plank && model.records.plank > 0 {
                let isRecord = elapsed > model.records.plank
                MetaPill(text: isRecord ? tr("New record!", "Neuer Rekord!") : tr("Best \(TimeCode.clock(model.records.plank))", "Rekord \(TimeCode.clock(model.records.plank))"),
                         symbol: isRecord ? "trophy.fill" : "trophy")
                    .animation(.snappy, value: isRecord)
            }
        }
    }
}

// MARK: - Breathing

/// Wim Hof: the breath count, the hold, the recovery breath, the rest – big in the middle; the breath itself swells
/// in the edge glow. The holds so far underneath.
private struct RoutineBreathingStage: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette

    var body: some View {
        let options = step.breathing
        let rounds = max(1, options.rounds)
        let round = model.currentBlock?.round ?? 1
        VStack(spacing: 10) {
            Text(verbatim: tr("Round \(round)/\(rounds)", "Runde \(round)/\(rounds)"))
                .eyebrowStyle()
                .opacity(0.85)
            switch model.currentBlock {
            case .breaths?:
                RoutineBreathCount(model: model, breaths: max(1, options.breaths), round: round, palette: palette)
            case .retention?:
                SessionHeroDigits(text: TimeCode.clock(model.blockElapsed), template: "00:00", colors: palette.digits,
                                  glow: palette.accent, countsDown: false,
                                  accessibilityText: tr("Holding \(TimeCode.clock(model.blockElapsed))", "Halten \(TimeCode.clock(model.blockElapsed))"))
                word(tr("Breathe out – and hold. Tap Breathe when you need air.", "Ausatmen – und halten. Tipp auf Atmen, wenn du Luft brauchst."))
                // The way out is the big button – said plainly, in small type.
                Label { Text(verbatim: tr("Unwell? Stop and breathe normally – ✕ ends the routine.", "Unwohl? Hör auf und atme normal – mit ✕ beendest du die Routine.")) } icon: {
                    Image(systemName: "exclamationmark.shield")
                }
                .font(.footnote)
                .multilineTextAlignment(.center)
                .opacity(0.8)
            case .recovery?:
                let duration = model.blockDuration ?? 20
                let seconds = model.blockElapsed
                SessionHeroDigits(text: "\(Int(max(0, duration - seconds).rounded(.up)))", template: "00", colors: palette.digits,
                                  glow: palette.accent)
                word(seconds < duration - WimHofPlan.recoveryBreath
                     ? tr("Breathe in deeply – and hold", "Tief einatmen – und halten")
                     : tr("Let go", "Loslassen"))
            case .rest?:
                let duration = model.blockDuration ?? WimHofPlan.restSeconds
                SessionHeroDigits(text: "\(Int(max(0, duration - model.blockElapsed).rounded(.up)))", template: "00",
                                  colors: palette.digits, glow: palette.accent)
                word(tr("Breathe normally", "Ganz normal atmen"))
            case nil:
                Spacer(minLength: 0)
            }
            if !model.holds.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(model.holds.enumerated()), id: \.offset) { i, hold in
                        MetaPill(text: "R\(i + 1) \(TimeCode.clock(hold))", symbol: "timer")
                    }
                }
            }
        }
    }

    private func word(_ text: String) -> some View {
        Text(verbatim: text)
            .sessionDisplay(22, relativeTo: .title2, weight: .regular)
            .multilineTextAlignment(.center)
            .contentTransition(.opacity)
    }
}

/// The breaths of a round: the number big, "In" / "Out" under it – a slow timeline of its own (5 per second is
/// plenty for a number and a word; the glow does the swelling).
private struct RoutineBreathCount: View {
    let model: RoutineRunModel
    let breaths: Int
    let round: Int
    let palette: VividPalette

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.2, paused: model.isPaused)) { context in
            let breath = model.wimHofBreath(at: context.date)
            VStack(spacing: 8) {
                if let breath {
                    SessionHeroDigits(text: "\(breath.number)", template: "00", colors: palette.digits, glow: palette.accent,
                                      countsDown: false, accessibilityText: "\(breath.number) / \(breaths)")
                    Text(verbatim: tr("\(breath.phase.title) · of \(breaths)", "\(breath.phase.title) · von \(breaths)"))
                        .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                        .contentTransition(.opacity)
                        .accessibilityHidden(true)
                } else {
                    SessionHeroDigits(text: "\(round)", template: "00", colors: palette.digits, glow: palette.accent, countsDown: false,
                                      accessibilityText: tr("Round \(round)", "Runde \(round)"))
                    Text(verbatim: tr("Breathe in deeply, let go", "Tief ein, locker aus"))
                        .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                }
            }
        }
    }
}

// MARK: - Prayer

/// A prayer: posture, title and text of the current part – or the bell and your turn, with its time big.
struct RoutinePrayerPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette

    var body: some View {
        let parts = step.prayer.parts
        if let part = model.currentPart {
            VStack(spacing: 14) {
                partProgress(count: parts.count)
                    .animation(.snappy, value: model.partIndex)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: tr("Part \(model.partIndex + 1) of \(parts.count)", "Teil \(model.partIndex + 1) von \(parts.count)")))
                if !part.posture.isEmpty {
                    Label { Text(verbatim: part.posture) } icon: { Image(systemName: "figure.stand") }
                        .font(.headline)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .glassEffect(model.postureChanged ? .regular.tint(palette.accent.opacity(0.5)) : .clear, in: .capsule)
                }
                if !part.title.isEmpty {
                    Text(verbatim: part.title)
                        .sessionDisplay(26, relativeTo: .title2)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                }
                if part.repeats > 1 {
                    MetaPill(text: tr("Say it \(part.repeats)×", "\(part.repeats)× sprechen"), symbol: "repeat")
                }
                switch step.prayer.mode {
                case .text:
                    PrayerTextView(text: part.text)
                case .audio:
                    if part.spoken && !part.text.isEmpty {
                        PrayerTextView(text: part.text)
                            .opacity(0.92)
                    } else {
                        PrayerByHeart(model: model, part: part, palette: palette)
                    }
                case .sounds:
                    PrayerByHeart(model: model, part: part, palette: palette)
                }
            }
            .id(part.id)
            .transition(.opacity)
        }
    }

    /// A bar per part – a long prayer (more than fit across a phone) gets one bar and "5 / 40" instead.
    @ViewBuilder
    private func partProgress(count: Int) -> some View {
        if count <= 24 {
            HStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(i <= model.partIndex ? AnyShapeStyle(palette.ribbon) : AnyShapeStyle(Color.white.opacity(0.2)))
                        .opacity(i == model.partIndex ? 1 : (i < model.partIndex ? 0.85 : 1))
                        .frame(width: i == model.partIndex ? 22 : 7, height: 7)
                }
            }
        } else {
            VStack(spacing: 6) {
                ProgressView(value: Double(min(count, model.partIndex + 1)), total: Double(count))
                    .tint(palette.accent)
                    .frame(maxWidth: 220)
                Text(verbatim: "\(model.partIndex + 1) / \(count)")
                    .font(.timer(13, weight: .medium))
                    .opacity(0.75)
            }
        }
    }
}

/// The words of a part – scrolls when they are longer than the screen (or the text is large).
private struct PrayerTextView: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(verbatim: text)
                .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                .lineSpacing(7)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 380)
    }
}

/// A part you know by heart (or sounds only): the bell rang, now it's your turn – its time left, big.
private struct PrayerByHeart: View {
    let model: RoutineRunModel
    let part: PrayerPart
    let palette: VividPalette

    var body: some View {
        let left = max(0, part.seconds - model.partElapsed)
        VStack(spacing: 10) {
            Label { Text(verbatim: part.spoken ? tr("Your turn", "Jetzt du") : tr("By heart – your turn", "Auswendig – jetzt du"))
            } icon: { Image(systemName: "bell.fill") }
                .font(.title3.weight(.medium))
            SessionHeroDigits(text: TimeCode.clock(left.rounded(.up)), template: RoutineClockText.template(part.seconds),
                              colors: palette.digits, glow: palette.accent,
                              accessibilityText: tr("\(TimeCode.clock(left.rounded(.up))) left", "noch \(TimeCode.clock(left.rounded(.up)))"))
                .frame(maxHeight: 220)
        }
    }
}

// MARK: - Audio

/// Incantations: the recording or affirmation playing now, and your turn in the gap.
struct RoutineAudioPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette

    var body: some View {
        let a = step.affirmations
        let isGap: Bool = {
            if case .gap = model.audioStage { return true }
            return false
        }()
        VStack(spacing: 18) {
            // Still in the middle – the edge glow carries the motion.
            Image(systemName: isGap ? "person.wave.2.fill" : "waveform")
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(palette.ribbon)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            Text(verbatim: model.audioLine)
                .sessionDisplay(32, relativeTo: .title, weight: .regular, italic: true)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .minimumScaleFactor(0.6)
                .id(model.audioLine)
                .transition(.opacity.combined(with: .offset(y: 8)))
                .animation(.easeInOut(duration: 0.6), value: model.audioLine)
            if isGap {
                Text(verbatim: tr("Now you – say it out loud.", "Jetzt du – sag es laut."))
                    .font(.headline)
                    .opacity(0.85)
            }
            let detailText = detail(a)
            if !detailText.isEmpty {
                Text(verbatim: detailText).eyebrowStyle().opacity(0.75)
            }
            if step.music.isOn, model.audioLine != step.music.displayTitle {
                Label { Text(verbatim: step.music.displayTitle).lineLimit(1) } icon: { Image(systemName: "music.note") }
                    .font(.caption)
                    .opacity(0.7)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func detail(_ a: AffirmationOptions) -> String {
        switch model.audioStage {
        case .file(let i):
            let count = max(1, model.audioFileCount)
            return tr("Recording \(i + 1) of \(count)", "Aufnahme \(i + 1) von \(count)")
        case .line(let i, let round), .gap(let i, let round, _):
            let rounds = max(1, a.repeats)
            let base = tr("Affirmation \(i + 1) of \(a.lines.count)", "Affirmation \(i + 1) von \(a.lines.count)")
            return rounds > 1 ? base + " · " + tr("round \(round + 1)/\(rounds)", "Durchgang \(round + 1)/\(rounds)") : base
        case .idle:
            return step.music.source == .library ? tr("Music app · until you tap done", "Musik-App · bis du auf Fertig tippst") : ""
        case .finished:
            return ""
        }
    }

    static func summary(_ a: AffirmationOptions) -> String {
        var parts: [String] = []
        if a.isEmpty { return tr("Your music – as long as you like", "Deine Musik – so lange du willst") }
        if !a.files.isEmpty {
            parts.append(a.files.count == 1 ? tr("1 recording", "1 Aufnahme") : tr("\(a.files.count) recordings", "\(a.files.count) Aufnahmen"))
        }
        let lines = a.lines.count
        if lines > 0 {
            let text = lines == 1 ? tr("1 affirmation", "1 Affirmation") : tr("\(lines) affirmations", "\(lines) Affirmationen")
            parts.append(a.repeats > 1 ? "\(text) × \(a.repeats)" : text)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Done

/// The clear end of a step: "Done!", the time it took, one line about it and what comes next – for a moment, then
/// the next step is ready. Back (or tapping the step) reopens it.
private struct RoutineDoneStage: View {
    let model: RoutineRunModel
    let step: RoutineStep
    let palette: VividPalette

    var body: some View {
        if let moment = model.doneMoment {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .symbolEffect(.bounce, value: moment.id)
                    Text(verbatim: RoutineSpeech.done)
                        .sessionDisplay(40, relativeTo: .largeTitle, maxScale: 1.2)
                }
                .foregroundStyle(palette.ribbon)
                .accessibilityElement(children: .combine)
                SessionHeroDigits(text: TimeCode.clock(moment.seconds), template: RoutineClockText.template(moment.seconds),
                                  colors: palette.doneDigits, glow: palette.accent, countsDown: false,
                                  accessibilityText: tr("Took \(TimeCode.clock(moment.seconds))", "Dauer \(TimeCode.clock(moment.seconds))"))
                if !moment.line.isEmpty {
                    Text(verbatim: moment.line)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                }
                VStack(spacing: 8) {
                    Text(verbatim: moment.nextTitle.map { tr("Next: \($0)", "Als Nächstes: \($0)") }
                         ?? tr("Last step – your summary is next", "Letzter Schritt – gleich deine Übersicht"))
                        .font(.subheadline.weight(.medium))
                        .opacity(0.9)
                    RoutineDrainBar(id: moment.id, seconds: RoutineRunModel.doneMomentSeconds, palette: palette)
                        .frame(maxWidth: 220)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// A thin bar that runs out while the done moment lasts.
private struct RoutineDrainBar: View {
    let id: UUID
    let seconds: TimeInterval
    let palette: VividPalette
    @State private var drained = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule()
                    .fill(palette.ribbon)
                    .frame(width: drained ? 0 : geo.size.width)
            }
        }
        .frame(height: 4)
        .onAppear { drain() }
        .onChange(of: id) { _, _ in drain() }
    }

    private func drain() {
        drained = false
        withAnimation(.linear(duration: seconds)) { drained = true }
    }
}
