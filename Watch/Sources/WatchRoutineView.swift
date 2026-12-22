import SwiftUI
import WatchKit
import MariaCore

/// The routine on the wrist. The middle page belongs to the step alone – a big clock, ring, orb or symbol, the text,
/// and the one button it needs (double tap presses it) – readable at a glance, usable with wet hands. Pause, skip and
/// end are one swipe to the right away, the whole sequence one swipe to the left. There is no close button: a run
/// ends on the controls page, and only after a second question.
struct WatchRoutineView: View {
    let model: WatchRoutineModel
    let onClose: () -> Void
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var page: WatchRunPage = .main
    @State private var asksToEnd = false
    /// The crown sets the Wim Hof rounds before the breathing starts.
    @FocusState private var crownOnRounds: Bool

    var body: some View {
        ZStack {
            RoutineBackdrop(model: model, dimmed: dimmed)
                .ignoresSafeArea()
            if model.isFinished {
                WatchRoutineSummary(model: model) { close() }
            } else if let step = model.step {
                TabView(selection: $page) {
                    controlsPage(step)
                        .tag(WatchRunPage.controls)
                    stepScreen(step)
                        .tag(WatchRunPage.main)
                    if hasSequence {
                        sequencePage
                            .tag(WatchRunPage.upNext)
                    }
                }
                .tabViewStyle(.page)
            }
        }
        .onAppear { model.start() }
        // A new step – after "Done", a skip or a timer that ran out: back to the step itself.
        .onChange(of: model.index) { _, _ in showStep() }
        // The crown belongs to the rounds only while the step is on screen.
        .onChange(of: page) { _, newPage in
            if newPage != .main { crownOnRounds = false }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugAskToEnd)) { _ in asksToEnd = true }
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugShowPage)) { note in
            page = WatchRunPage.debug(note.object as? String)
        }
        #endif
        .confirmationDialog(Text(verbatim: model.routine.endQuestion), isPresented: $asksToEnd, titleVisibility: .visible) {
            Button(role: .destructive) { model.end() } label: { Text(verbatim: model.routine.endTitle) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Keep going", "Weitermachen")) }
        } message: {
            Text(verbatim: tr("What you did so far is kept.", "Was du bisher geschafft hast, bleibt gespeichert."))
        }
    }

    private func close() {
        model.close()
        onClose()
    }

    private func showStep() {
        guard page != .main else { return }
        withAnimation(.easeInOut(duration: 0.3)) { page = .main }
    }

    /// The double tap presses the step's button – only while the step itself is on screen.
    private var doubleTapEnabled: Bool { page == .main && !model.isWaterLocked }

    /// A prayer or incantations step that runs: the words get the room, the button shrinks to a circle.
    private var isReading: Bool {
        model.state == .running && (model.mode == .prayer || model.mode == .audio)
    }

    // MARK: The step (middle page)

    private func stepScreen(_ step: RoutineStep) -> some View {
        let single = model.steps.count == 1
        return VStack(spacing: 4) {
            // A prayer or an incantation on its own has no steps to show – the dots would say nothing.
            if !single {
                HStack(spacing: 4) {
                    StepDots(model: model)
                    Spacer(minLength: 4)
                    pulseBadge
                }
            }
            HStack(spacing: 5) {
                Image(systemName: step.symbol)
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                Text(verbatim: step.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                if single { pulseBadge }
            }
            Group {
                if typeSize.isAccessibilitySize && !isReading {
                    // Large text: the step scrolls instead of being cut.
                    ScrollView { center(step) }
                } else {
                    center(step)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            mainAction(step)
                // Always-On: the button steps back, the clock and the words stay bright.
                .opacity(dimmed ? 0.3 : 1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var pulseBadge: some View {
        if let pulse = model.pulse {
            HStack(spacing: 2) {
                Image(systemName: "heart.fill").foregroundStyle(.red)
                Text(verbatim: "\(pulse)")
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: tr("Pulse \(pulse)", "Puls \(pulse)")))
        }
    }

    @ViewBuilder
    private func center(_ step: RoutineStep) -> some View {
        switch model.state {
        case .countdown(let count):
            countdown(count)
        case .ready:
            ready(step)
        case .running:
            running(step)
                .overlay {
                    // Paused: one tap on the word goes on – no need to swipe to the controls for that.
                    if model.isPaused {
                        PausedBadge { model.togglePause() }
                    }
                }
        }
    }

    // MARK: Before the step

    private func countdown(_ count: Int) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: "\(count)")
                .font(.system(size: 64, weight: .light, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
                .animation(.easeOut(duration: 0.25), value: count)
            Text(verbatim: countdownCaption)
                .font(.caption2)
                .multilineTextAlignment(.center)
                .opacity(0.85)
        }
    }

    private var countdownCaption: String {
        switch model.mode {
        case .timer, .challenge:
            return tr("Goal \(TimeCode.clock(Double(model.target)))", "Ziel \(TimeCode.clock(Double(model.target)))")
        case .breathing:
            return tr("Sit or lie down", "Setz oder leg dich hin")
        case .check, .prayer, .audio:
            return ""
        }
    }

    /// Everything where it fits; on 40 / 41 mm without the big symbol and the note, scrolling as a last resort – so
    /// nothing slides under the title or the buttons.
    private func ready(_ step: RoutineStep) -> some View {
        ViewThatFits(in: .vertical) {
            readyContent(step, density: .full)
            readyContent(step, density: .compact)
            readyContent(step, density: .minimal)
            ScrollView { readyContent(step, density: .compact) }
        }
    }

    /// How much the ready screen shows: everything, without decoration and notes, or just the essentials.
    private enum Density { case full, compact, minimal }

    @ViewBuilder
    private func readyContent(_ step: RoutineStep, density: Density) -> some View {
        let compact = density != .full
        VStack(spacing: 3) {
            switch model.mode {
            case .timer:
                Text(verbatim: TimeCode.clock(Double(model.preferredChoice)))
                    .font(Self.clockFont)
                    .monospacedDigit()
                    .opacity(0.9)
                record
            case .challenge:
                Text(verbatim: TimeCode.clock(Double(step.seconds)))
                    .font(Self.clockFont)
                    .monospacedDigit()
                    .opacity(0.9)
                Text(verbatim: tr("Goal", "Ziel")).font(.caption2).opacity(0.8)
                record
            case .breathing:
                rounds(compact: compact)
                if density != .minimal {
                    // Pace and record on one line.
                    HStack(spacing: 6) {
                        Text(verbatim: "× \(model.breathsPerRound) · \(WimHofOptions.paceTitle(step.breathing.secondsPerBreath))")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        record
                    }
                }
            case .prayer:
                if !compact {
                    Image(systemName: step.prayer.mode.symbol).font(.system(size: 30))
                }
                Text(verbatim: "\(step.prayer.mode.title) · " + tr("\(model.partCount) parts", "\(model.partCount) Teile"))
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            case .audio:
                if !compact {
                    Image(systemName: "waveform").font(.system(size: 30))
                }
                Text(verbatim: audioSummary(step))
                    .font(.footnote)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
            case .check:
                if !compact {
                    Image(systemName: step.symbol).font(.system(size: 36))
                }
            }
            if let hint = model.emptyHint {
                Text(verbatim: hint)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            } else if !compact, !step.note.isEmpty {
                Text(verbatim: step.note)
                    .font(.caption2)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .opacity(0.8)
            }
        }
    }

    /// Wim Hof rounds before the start: the crown turns them (− / + too).
    private func rounds(compact: Bool) -> some View {
        HStack(spacing: 8) {
            Button { model.changeRounds(by: -1) } label: { Image(systemName: "minus") }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .frame(width: 40, height: 40)
                .disabled(model.rounds <= 1)
                .accessibilityLabel(Text(verbatim: tr("One round less", "Eine Runde weniger")))
            Group {
                if compact {
                    // One line, as high as the buttons.
                    Text(verbatim: "\(model.rounds) " + (model.rounds == 1 ? tr("round", "Runde") : tr("rounds", "Runden")))
                        .font(.headline.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    VStack(spacing: 0) {
                        Text(verbatim: "\(model.rounds)")
                            .font(.system(size: 30, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(.snappy, value: model.rounds)
                        Text(verbatim: model.rounds == 1 ? tr("round", "Runde") : tr("rounds", "Runden"))
                            .font(.caption2)
                            .opacity(0.8)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 10).strokeBorder(crownOnRounds ? Color.green : Color.clear, lineWidth: 1.5))
            .focusable()
            .focused($crownOnRounds)
            .digitalCrownRotation(roundsBinding, from: 1, through: 10, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onTapGesture { crownOnRounds = true }
            .onAppear { if page == .main { crownOnRounds = true } }
            .accessibilityElement(children: .combine)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: model.changeRounds(by: 1)
                case .decrement: model.changeRounds(by: -1)
                @unknown default: break
                }
            }
            Button { model.changeRounds(by: 1) } label: { Image(systemName: "plus") }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .frame(width: 40, height: 40)
                .disabled(model.rounds >= 10)
                .accessibilityLabel(Text(verbatim: tr("One round more", "Eine Runde mehr")))
        }
    }

    private var roundsBinding: Binding<Double> {
        Binding(get: { Double(model.rounds) }, set: { model.setRounds(Int($0.rounded())) })
    }

    /// Your record for the plank, the cold or the longest hold.
    @ViewBuilder
    private var record: some View {
        if model.best > 0 {
            Label {
                Text(verbatim: tr("Record \(TimeCode.clock(model.best))", "Rekord \(TimeCode.clock(model.best))"))
            } icon: {
                Image(systemName: "trophy.fill")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.yellow)
        }
    }

    private func audioSummary(_ step: RoutineStep) -> String {
        var parts: [String] = []
        let files = model.audioItems.filter { if case .file = $0 { return true } else { return false } }.count
        if files > 0 { parts.append(files == 1 ? tr("1 recording", "1 Aufnahme") : tr("\(files) recordings", "\(files) Aufnahmen")) }
        let lines = step.affirmations.lines.count
        if lines > 0 {
            var text = lines == 1 ? tr("1 affirmation", "1 Affirmation") : tr("\(lines) affirmations", "\(lines) Affirmationen")
            if step.affirmations.repeats > 1 { text += " × \(step.affirmations.repeats)" }
            parts.append(text)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: While it runs

    @ViewBuilder
    private func running(_ step: RoutineStep) -> some View {
        switch model.mode {
        case .check:
            checkStep(step)
        case .timer, .challenge:
            goalClock
        case .breathing:
            breathing
        case .prayer:
            prayer(step)
        case .audio:
            incantations
        }
    }

    /// A step you just do (water, teeth …): its symbol is the hero, the note below, the time small. A long note on
    /// 40 / 41 mm gets a smaller symbol, then scrolls – it never runs under the title or the button.
    private func checkStep(_ step: RoutineStep) -> some View {
        ViewThatFits(in: .vertical) {
            checkContent(step, symbolSize: 42)
            checkContent(step, symbolSize: 26)
            ScrollView { checkContent(step, symbolSize: 26) }
        }
    }

    private func checkContent(_ step: RoutineStep, symbolSize: CGFloat) -> some View {
        VStack(spacing: 3) {
            Image(systemName: step.symbol)
                .font(.system(size: symbolSize, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            if let hint = model.emptyHint {
                Text(verbatim: hint)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            } else if !step.note.isEmpty {
                Text(verbatim: step.note)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
            }
            Text(verbatim: model.clockText)
                .font(.caption2.monospacedDigit())
                .opacity(0.75)
        }
    }

    /// Timer and challenge: a ring towards the goal, then the time past it – with fire on the plank.
    private var goalClock: some View {
        let overtime = model.isOvertime
        let challenge = model.mode == .challenge
        let stage = model.stage
        // The ring gets whatever height is left between title and buttons (about 65 pt on 40/41 mm), so the clock
        // is sized from the ring and kept inside its inscribed width – a fixed 40 pt font was cut to "3…" there.
        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                if !overtime {
                    Circle().stroke(.white.opacity(0.2), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: model.progress)
                        .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(dimmed ? nil : .linear(duration: 1), value: model.progress)
                }
                VStack(spacing: 0) {
                    if challenge && overtime {
                        Image(systemName: "flame.fill")
                            .font(.title3)
                            .foregroundStyle(.yellow)
                            .scaleEffect(0.9 + 0.5 * stage.fire)
                            .symbolEffect(.pulse, options: .repeating, isActive: !dimmed && !model.isPaused)
                    }
                    Text(verbatim: model.clockText)
                        .font(.system(size: max(18, side * 0.3), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    Text(verbatim: goalCaption(stage: stage, challenge: challenge, overtime: overtime))
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .opacity(0.9)
                }
                .frame(maxWidth: overtime ? side : side * 0.74)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(2)
    }

    private func goalCaption(stage: ChallengeStage, challenge: Bool, overtime: Bool) -> String {
        let total = TimeCode.clock(model.elapsed.rounded(.down))
        if challenge { return overtime ? "\(stage.headline) · \(total)" : stage.headline }
        if overtime { return "\(RoutineSpeech.done) · \(total)" }
        return model.line.isEmpty ? tr("of \(TimeCode.clock(Double(model.target)))", "von \(TimeCode.clock(Double(model.target)))") : model.line
    }

    /// Wim Hof: the orb breathes with you, "17/30", the hold time, the recovery breath.
    private var breathing: some View {
        let round = model.block?.round ?? 1
        return VStack(spacing: 2) {
            BreathOrb(scale: model.orbScale, animation: .easeInOut(duration: 0.2), animationValue: model.orbScale,
                      inner: BreathOrb<EmptyView>.iceInner, outer: BreathOrb<EmptyView>.iceOuter, dimmed: dimmed) {
                orbLabel
            }
            .frame(maxWidth: 96, maxHeight: 96)
            .contentShape(Circle())
            // While holding, the whole orb is the "Breathe" button – eyes closed, tap anywhere on it.
            .onTapGesture { model.breathe() }
            Text(verbatim: tr("Round \(round)/\(model.rounds)", "Runde \(round)/\(model.rounds)"))
                .font(.caption2.monospacedDigit())
                .opacity(0.85)
        }
    }

    @ViewBuilder
    private var orbLabel: some View {
        switch model.block {
        case .breaths?:
            if let breath = model.breath {
                VStack(spacing: -2) {
                    Text(verbatim: "\(breath.number)")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(verbatim: "/\(model.breathsPerRound)")
                        .font(.caption2.monospacedDigit())
                        .opacity(0.8)
                }
            } else {
                Text(verbatim: model.line.isEmpty ? BreathPhase.inhale.title : model.line)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 6)
            }
        case .retention?:
            VStack(spacing: 0) {
                Text(verbatim: TimeCode.clock(model.blockElapsed.rounded(.down)))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(verbatim: tr("Hold", "Halten")).font(.caption2)
            }
        case .recovery?:
            VStack(spacing: 0) {
                Text(verbatim: recoveryWord)
                    .font(.footnote.weight(.semibold))
                    .minimumScaleFactor(0.6)
                if let left = recoveryHoldLeft {
                    Text(verbatim: "\(left)")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
        case .rest?:
            VStack(spacing: 0) {
                Text(verbatim: tr("Breathe normally", "Normal atmen"))
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
                if let left = model.blockRemaining {
                    Text(verbatim: "\(Int(left.rounded(.up)))")
                        .font(.title3.monospacedDigit())
                }
            }
        case nil:
            EmptyView()
        }
    }

    /// Recovery: breathe in, hold (counting down), let go.
    private var recoveryWord: String {
        let total = (model.blockRemaining ?? 0) + model.blockElapsed
        if model.blockElapsed < WimHofPlan.recoveryBreath { return BreathPhase.inhale.title }
        if model.blockElapsed < total - WimHofPlan.recoveryBreath { return BreathPhase.holdIn.title }
        return BreathPhase.holdOut.title
    }

    private var recoveryHoldLeft: Int? {
        guard let remaining = model.blockRemaining else { return nil }
        let total = remaining + model.blockElapsed
        let holdEnd = total - WimHofPlan.recoveryBreath
        guard model.blockElapsed >= WimHofPlan.recoveryBreath, model.blockElapsed < holdEnd else { return nil }
        return Int((holdEnd - model.blockElapsed).rounded(.up))
    }

    /// The prayer part: title with posture and repeats, then the text – all of it scrolls with the crown, so on the
    /// smallest watch the words get the room between the title and the small button row.
    @ViewBuilder
    private func prayer(_ step: RoutineStep) -> some View {
        if let part = model.part {
            let byHeart = step.prayer.mode == .audio && !part.spoken
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if !part.title.isEmpty || !part.posture.isEmpty || part.repeats > 1 || byHeart {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            if !part.title.isEmpty {
                                Text(verbatim: part.title)
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            if !part.posture.isEmpty {
                                Text(verbatim: part.posture)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(.white.opacity(0.2)))
                                    .fixedSize()
                            }
                            if part.repeats > 1 {
                                Text(verbatim: "\(part.repeats)×")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(.white.opacity(0.2)))
                                    .fixedSize()
                            }
                            if byHeart {
                                Image(systemName: "brain.head.profile")
                                    .font(.caption2)
                                    .opacity(0.8)
                                    .accessibilityLabel(Text(verbatim: tr("By heart", "Auswendig")))
                            }
                        }
                    }
                    if !part.text.isEmpty {
                        Text(verbatim: part.text)
                            .font(step.prayer.mode == .text ? .body : .footnote)
                            .opacity(byHeart ? 0.7 : 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // The last line can scroll clear of the fade above the button row.
                .padding(.bottom, 12)
            }
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.84),
                                       .init(color: .black.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .id(model.partIndex)
        }
    }

    /// Incantations: the recording playing or the affirmation spoken right now.
    private var incantations: some View {
        VStack(spacing: 4) {
            switch model.audioItem {
            case .file(let title, _)?:
                Image(systemName: "waveform")
                    .font(.system(size: 30))
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !model.isPaused && !dimmed)
                Text(verbatim: title.isEmpty ? tr("Recording", "Aufnahme") : title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            case .line(let text)?:
                Text(verbatim: text)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.5)
            case nil:
                EmptyView()
            }
        }
    }

    // MARK: The one button of the step

    /// Start (or the timer's goals) before the step, the step's own action while it runs, nothing in the countdown.
    @ViewBuilder
    private func mainAction(_ step: RoutineStep) -> some View {
        if model.isWaterLocked {
            // The screen ignores taps now; the routine goes on by itself.
            HStack(spacing: 4) {
                Image(systemName: "drop.fill")
                Text(verbatim: tr("Turn the crown to unlock", "Krone drehen zum Entsperren"))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .font(.caption2.weight(.semibold))
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(.black.opacity(0.35)))
        } else {
            switch model.state {
            case .ready:
                HStack(spacing: 6) { readyButtons }
            case .countdown:
                EmptyView()
            case .running:
                if isReading {
                    readingAction
                } else {
                    primaryButton
                }
            }
        }
    }

    @ViewBuilder
    private var readyButtons: some View {
        if model.mode == .timer && model.choices.count > 1 {
            ForEach(model.choices, id: \.self) { seconds in
                choiceButton(seconds)
            }
        } else if model.emptyHint != nil {
            // Nothing to play here yet: just tick it off.
            Button { model.complete() } label: {
                FittingLabel(title: tr("Done", "Erledigt"), symbol: "checkmark")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled)
        } else {
            Button {
                model.begin()
            } label: {
                Label {
                    Text(verbatim: tr("Start", "Starten"))
                } icon: {
                    Image(systemName: "play.fill")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled)
        }
    }

    /// Timer quick choices (1 min / 2 min) – the one you picked last time stands out, and the double tap takes it.
    @ViewBuilder
    private func choiceButton(_ seconds: Int) -> some View {
        let title = seconds % 60 == 0 ? tr("\(seconds / 60) min", "\(seconds / 60) Min.") : TimeCode.clock(Double(seconds))
        if seconds == model.preferredChoice {
            Button { model.begin(target: seconds) } label: {
                Text(verbatim: title).font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled)
        } else {
            Button { model.begin(target: seconds) } label: {
                Text(verbatim: title).font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        if model.isHolding {
            // Eyes closed: a double tap ends the hold.
            Button { model.breathe() } label: {
                FittingLabel(title: tr("Breathe", "Atmen"), symbol: "lungs.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.cyan)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled)
        } else {
            Button { model.complete() } label: {
                FittingLabel(title: tr("Done", "Erledigt"), symbol: "checkmark")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled)
        }
    }

    /// Prayers and incantations: where you are on the left, a round "Next" on the right – "Done" only on the last
    /// part, so a tap never skips the rest.
    private var readingAction: some View {
        let last = model.isLastPart
        let current = model.mode == .prayer ? model.partIndex + 1 : model.audioIndex + 1
        let count = model.mode == .prayer ? model.partCount : model.audioItems.count
        return HStack(spacing: 6) {
            Text(verbatim: "\(min(current, count))/\(count)")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .opacity(0.85)
                .contentTransition(.numericText())
                .accessibilityLabel(Text(verbatim: tr("Part \(min(current, count)) of \(count)", "Teil \(min(current, count)) von \(count)")))
            Spacer(minLength: 0)
            Button { model.next() } label: {
                Image(systemName: last ? "checkmark" : "forward.fill")
                    .font(.headline)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(last ? .green : .indigo)
            .disabled(model.isPaused)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled && !model.isPaused)
            .accessibilityLabel(Text(verbatim: last ? tr("Done", "Erledigt") : tr("Next", "Weiter")))
        }
    }

    // MARK: Controls (left page)

    /// The control besides End, Pause and Skip: what the big button does not do on its own.
    private enum ExtraControl { case done, finishNow, none }

    private func extraControl(_ step: RoutineStep) -> ExtraControl {
        let running = model.state == .running
        if running && model.isHolding { return .done }
        if isReading { return .finishNow }
        if model.state == .ready && model.mode == .check && model.emptyHint == nil { return .done }
        return .none
    }

    /// End, pause, skip – then "Done" or "Finish now" where the big button does something else, and the water lock
    /// or Mute in a free cell. Big targets in the same places as in a session, the way the Workout app has them.
    /// A prayer or an incantation on its own has no step to skip.
    private func controlsPage(_ step: RoutineStep) -> some View {
        var controls = [
            WatchRunControlItem(id: "end", title: tr("End", "Beenden"), symbol: "xmark", tint: .red) { asksToEnd = true },
            WatchRunControlItem(id: "pause", title: model.isPaused ? tr("Resume", "Weiter") : tr("Pause", "Pause"),
                                symbol: model.isPaused ? "play.fill" : "pause.fill", tint: .yellow,
                                isEnabled: model.state == .running) {
                model.togglePause()
                showStep()
            },
        ]
        if model.steps.count > 1 {
            controls.append(WatchRunControlItem(id: "skip", title: tr("Skip step", "Überspringen"), symbol: "forward.end.fill",
                                                tint: .cyan) { model.skip() })
        }
        switch extraControl(step) {
        case .done:
            controls.append(WatchRunControlItem(id: "done", title: tr("Done", "Erledigt"), symbol: "checkmark", tint: .green) {
                model.complete()
                showStep()
            })
        case .finishNow:
            controls.append(WatchRunControlItem(id: "finish", title: tr("Finish now", "Abschließen"), symbol: "checkmark.circle",
                                                tint: .green, isEnabled: !model.isPaused) {
                model.complete()
                showStep()
            })
        case .none:
            break
        }
        var mute: [WatchRunControlItem] = []
        if model.hasVoice {
            mute.append(WatchRunControlItem(id: "voice", title: model.isVoiceMuted ? tr("Voice on", "Stimme an") : tr("Mute", "Stumm"),
                                            symbol: model.isVoiceMuted ? "speaker.wave.2.fill" : "speaker.slash.fill", tint: .mint) {
                model.toggleVoice()
            })
        }
        var water: [WatchRunControlItem] = []
        if model.canLockWater {
            water.append(WatchRunControlItem(id: "water", title: tr("Water lock", "Wassersperre"), symbol: "drop.fill", tint: .blue) {
                model.lockWaterNow()
                showStep()
            })
        }
        // While reading, muting is what you need; otherwise the water lock (the shower) comes first.
        for item in (isReading ? mute + water : water + mute) where controls.count < 4 {
            controls.append(item)
        }
        return WatchRunControlsPage(controls: controls)
    }

    // MARK: Sequence (right page)

    /// The steps of the routine – or, for a prayer or an incantation on its own, its parts – with what is done.
    private var hasSequence: Bool {
        model.steps.count > 1 || (model.mode == .prayer && model.partCount > 1) || (model.mode == .audio && model.audioItems.count > 1)
    }

    /// The row of the step (or part) running now – the page opens there.
    private var currentRow: Int {
        if model.steps.count > 1 { return model.index }
        return model.mode == .prayer ? model.partIndex : model.audioIndex
    }

    private var sequencePage: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: tr("Sequence", "Ablauf"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 2)
                    if model.steps.count > 1 {
                        ForEach(Array(model.steps.enumerated()), id: \.offset) { i, step in
                            WatchSequenceRow(symbol: step.symbol, number: i + 1, title: step.displayTitle,
                                             detail: TimeCode.minutes(step.estimatedSeconds), dot: model.dot(i))
                                .id(i)
                        }
                    } else if model.mode == .prayer, let step = model.step {
                        ForEach(Array(step.prayer.parts.enumerated()), id: \.offset) { i, part in
                            WatchSequenceRow(symbol: nil, number: i + 1, title: Self.partTitle(part, number: i + 1), detail: nil,
                                             dot: partDot(i, of: model.partIndex))
                                .id(i)
                        }
                    } else {
                        ForEach(Array(model.audioItems.enumerated()), id: \.offset) { i, item in
                            WatchSequenceRow(symbol: nil, number: i + 1, title: Self.itemTitle(item), detail: nil,
                                             dot: partDot(i, of: model.audioIndex))
                                .id(i)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
            }
            .onAppear { proxy.scrollTo(currentRow, anchor: .center) }
            .onChange(of: currentRow) { _, row in
                withAnimation { proxy.scrollTo(row, anchor: .center) }
            }
        }
    }

    private func partDot(_ i: Int, of current: Int) -> WatchRoutineModel.Dot {
        if model.state != .running { return i == 0 ? .current : .upcoming }
        return i < current ? .done : i == current ? .current : .upcoming
    }

    /// A part without a title shows its first words.
    private static func partTitle(_ part: PrayerPart, number: Int) -> String {
        if !part.title.isEmpty { return part.title }
        let words = part.text.split(whereSeparator: \.isWhitespace).prefix(5).joined(separator: " ")
        return words.isEmpty ? tr("Part \(number)", "Teil \(number)") : words + " …"
    }

    private static func itemTitle(_ item: WatchRoutineModel.AudioItem) -> String {
        switch item {
        case .file(let title, _): return title.isEmpty ? tr("Recording", "Aufnahme") : title
        case .line(let text): return text
        }
    }

    static let clockFont = Font.system(size: 44, weight: .semibold, design: .rounded)
}

/// One dot per step: done, skipped, the current one (wide) and the ones ahead.
private struct StepDots: View {
    let model: WatchRoutineModel

    var body: some View {
        let count = model.steps.count
        let size: CGFloat = count > 10 ? 4 : 6
        HStack(spacing: count > 10 ? 2 : 3) {
            ForEach(0..<count, id: \.self) { i in
                switch model.dot(i) {
                case .done:
                    Circle().fill(.white).frame(width: size, height: size)
                case .skipped:
                    Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1).frame(width: size, height: size)
                case .current:
                    Capsule().fill(.white).frame(width: size * 2.4, height: size)
                case .upcoming:
                    Circle().fill(.white.opacity(0.3)).frame(width: size, height: size)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tr("Step \(model.index + 1) of \(count)", "Schritt \(model.index + 1) von \(count)")))
    }
}

/// The colours behind a step – the plank's change with its stages and catch fire past the goal.
private struct RoutineBackdrop: View {
    let model: WatchRoutineModel
    let dimmed: Bool

    var body: some View {
        let look = Self.look(model)
        let fire = !dimmed && !model.isFinished && model.mode == .challenge && model.isOvertime ? model.stage.fire : 0
        ZStack(alignment: .bottom) {
            LinearGradient(colors: look.colors, startPoint: .top, endPoint: .bottom)
                .id(look.key)
                .transition(.opacity)
            if fire > 0 {
                RoutineFire(intensity: fire, paused: model.isPaused)
                    .frame(maxWidth: .infinity)
                    .frame(height: 60 + 90 * fire)
                    .transition(.opacity)
            }
            Color.black.opacity(dimmed ? 0.6 : 0.12)
        }
        .animation(.easeInOut(duration: 1), value: look.key)
        .animation(.easeInOut(duration: 1), value: fire > 0)
    }

    private static func hsb(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Color {
        WatchHues.hsb(hue, saturation, brightness)
    }

    private static func color(_ value: RoutineHSB) -> Color {
        Color(hue: value.hue, saturation: value.saturation, brightness: value.brightness)
    }

    private static func look(_ model: WatchRoutineModel) -> (colors: [Color], key: String) {
        if model.isFinished {
            return (WatchHues.finished, "finished")
        }
        let step = model.step
        let key = "\(model.index)"
        switch model.mode {
        case .challenge:
            let stage = model.stage
            // A new key every 10 seconds: the plank fades into its next look.
            return ([color(stage.primary), color(stage.secondary)], "\(key)-\(stage.tens)-\(stage.stage)")
        case .timer:
            if step?.effect == .cold { return ([hsb(0.55, 0.7, 0.55), hsb(0.6, 0.8, 0.2)], key) }
            return ([hsb(0.58, 0.4, 0.42), hsb(0.62, 0.45, 0.18)], key)
        case .breathing:
            let holding = model.isHolding
            return (holding ? [hsb(0.62, 0.7, 0.3), hsb(0.68, 0.8, 0.1)] : [hsb(0.53, 0.65, 0.45), hsb(0.62, 0.75, 0.16)], "\(key)-\(holding)")
        case .prayer:
            return (WatchHues.prayer, key)
        case .audio:
            return (WatchHues.incantation, key)
        case .check:
            switch step?.effect {
            case .water?: return ([hsb(0.56, 0.6, 0.5), hsb(0.6, 0.7, 0.2)], key)
            case .teeth?: return ([hsb(0.46, 0.45, 0.45), hsb(0.55, 0.55, 0.18)], key)
            default: return ([hsb(0.62, 0.3, 0.38), hsb(0.66, 0.35, 0.15)], key)
            }
        }
    }
}

/// Flames along the bottom past the plank's goal – they grow with `intensity` (0 … 1).
struct RoutineFire: View {
    let intensity: Double
    /// Holds the flames still while the plank is paused (no 30 fps redraws for nothing).
    var paused = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                context.blendMode = .plusLighter
                let count = 7
                let slot = size.width / CGFloat(count)
                for layer in 0..<2 {
                    let core = layer == 1
                    for i in 0..<count {
                        let seed = Double(i) * 1.37 + (core ? 0.6 : 0)
                        let speed = 6.0 + Double(i % 3)
                        let flicker = 0.72 + 0.28 * sin(time * speed + seed * 3)
                        let tall = (i % 2 == 0 ? 1.0 : 0.78) * (core ? 0.55 : 1.0)
                        let reach = (0.35 + 0.65 * intensity) * flicker * tall
                        let height = size.height * CGFloat(reach)
                        let width = slot * (core ? 0.9 : 1.6)
                        let x = slot * (CGFloat(i) + 0.5)
                        let sway = CGFloat(sin(time * 2.6 + seed)) * width * 0.18
                        let bottom = size.height
                        var flame = Path()
                        flame.move(to: CGPoint(x: x - width / 2, y: bottom))
                        flame.addQuadCurve(to: CGPoint(x: x + sway, y: bottom - height),
                                           control: CGPoint(x: x - width * 0.55, y: bottom - height * 0.45))
                        flame.addQuadCurve(to: CGPoint(x: x + width / 2, y: bottom),
                                           control: CGPoint(x: x + width * 0.55, y: bottom - height * 0.45))
                        flame.closeSubpath()
                        let colors: [Color] = core ? [.yellow, .orange.opacity(0)] : [.red, .orange, .yellow.opacity(0)]
                        context.fill(flame, with: .linearGradient(Gradient(colors: colors),
                                                                  startPoint: CGPoint(x: x, y: bottom),
                                                                  endPoint: CGPoint(x: x, y: bottom - height)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One line of a run's sequence: the step's symbol (or number) tinted by its state – done green, skipped faint, the
/// one running now bold behind a green bar. One line each, so nothing wraps on 40 mm.
struct WatchSequenceRow: View {
    let symbol: String?
    let number: Int
    let title: String
    let detail: String?
    let dot: WatchRoutineModel.Dot

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(dot == .current ? Color.green : Color.clear)
                .frame(width: 3, height: 18)
            Group {
                if let symbol {
                    Image(systemName: symbol)
                } else {
                    Text(verbatim: "\(number)")
                        .monospacedDigit()
                }
            }
            .font(.caption2.weight(.bold))
            .foregroundStyle(tint)
            .frame(width: 16)
            Text(verbatim: title)
                .font(.footnote.weight(dot == .current ? .semibold : .regular))
                .lineLimit(1)
            Spacer(minLength: 2)
            if let detail {
                Text(verbatim: detail)
                    .font(.caption2.monospacedDigit())
                    .opacity(0.6)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .opacity(dot == .skipped ? 0.4 : dot == .done ? 0.8 : 1)
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: value))
    }

    private var tint: Color {
        switch dot {
        case .done: return .green
        case .current: return .white
        case .skipped, .upcoming: return .white.opacity(0.7)
        }
    }

    private var value: String {
        switch dot {
        case .done: return tr("done", "erledigt")
        case .skipped: return tr("skipped", "übersprungen")
        case .current: return tr("now", "jetzt")
        case .upcoming: return ""
        }
    }
}
