import SwiftUI
import WatchKit
import MariaCore

/// The routine on the wrist. The middle page belongs to the step alone – the time as large as the screen allows, the
/// step's words, and the one button it needs (double tap presses it) – readable at a glance, usable with wet hands.
/// The motion lives in the frame (`RoutineStage`): light around the display's edge moving inward with the progress,
/// the breath and the last seconds; nothing pulses in the middle. Pause, back, skip and end are one swipe to the right
/// away (with Maria's volume), the whole sequence one swipe to the left – a finished step there is one tap from coming
/// back. There is no close button: a run ends on the controls page, and only after a second question.
struct WatchRoutineView: View {
    let model: WatchRoutineModel
    let onClose: () -> Void
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: WatchRunPage = .main
    @State private var asksToEnd = false
    /// A finished step tapped in the sequence while the step on screen has run a while – asks first.
    @State private var backTarget: Int?
    /// The crown sets the Wim Hof rounds before the breathing starts …
    @FocusState private var crownOnRounds: Bool
    /// … and Maria's volume otherwise (the same setting as − / + on the controls page and the slider in Settings).
    @FocusState private var crownOnVolume: Bool
    @State private var crownVolume = Double(WatchSound.volume)
    @State private var volumeTurns = 0
    @State private var showsVolume = false

    var body: some View {
        let look = RoutineLook.of(model)
        return ZStack {
            RoutineStage(look: look, glow: glow, dimmed: dimmed, reduceMotion: reduceMotion,
                         isActive: scenePhase == .active, quiet: page != .main || model.isFinished)
            if model.isFinished {
                WatchRoutineSummary(model: model) { close() }
            } else if let step = model.step {
                TabView(selection: $page) {
                    controlsPage(step)
                        .tag(WatchRunPage.controls)
                    stepScreen(step, look: look)
                        .tag(WatchRunPage.main)
                    if hasSequence {
                        sequencePage
                            .tag(WatchRunPage.upNext)
                    }
                }
                .tabViewStyle(.page)
            } else if model.isWrappingUp {
                wrapUp
            }
        }
        .onAppear {
            model.start()
            refocus()
        }
        // A new step – after "Done", a skip, a timer that ran out or going back: the step itself.
        .onChange(of: model.index) { _, _ in showStep() }
        .onChange(of: page) { _, _ in refocus() }
        .onChange(of: model.state) { _, _ in refocus() }
        .onChange(of: model.isWaterLocked) { _, _ in refocus() }
        // The crown on the step and − / + on the controls page set the same volume.
        .onChange(of: crownVolume) { _, value in
            model.setVolume(value)
            if page == .main { volumeTurns += 1 }
        }
        .task(id: volumeTurns) {
            guard volumeTurns > 0 else { return }
            withAnimation(.easeOut(duration: 0.15)) { showsVolume = true }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { showsVolume = false }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugAskToEnd)) { _ in asksToEnd = true }
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugShowPage)) { note in
            page = WatchRunPage.debug(note.object as? String)
        }
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugShowVolume)) { _ in showsVolume = true }
        #endif
        .confirmationDialog(Text(verbatim: model.routine.endQuestion), isPresented: $asksToEnd, titleVisibility: .visible) {
            Button(role: .destructive) { model.end() } label: { Text(verbatim: model.routine.endTitle) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Keep going", "Weitermachen")) }
        } message: {
            Text(verbatim: tr("What you did so far is kept.", "Was du bisher geschafft hast, bleibt gespeichert."))
        }
        .confirmationDialog(Text(verbatim: backQuestion), isPresented: asksToGoBack, titleVisibility: .visible,
                            presenting: backTarget) { target in
            Button { goBack(to: target) } label: { Text(verbatim: tr("Go back", "Zurückgehen")) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Stay here", "Hierbleiben")) }
        } message: { _ in
            Text(verbatim: tr("The step on screen comes again afterwards.", "Der aktuelle Schritt kommt danach wieder."))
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

    /// The double tap presses the step's button – only while the step itself is on screen, and not while the moment
    /// of the step before still covers it (two quick double taps must not finish two steps).
    private var doubleTapEnabled: Bool { page == .main && !model.isWaterLocked && model.moment == nil }

    /// A prayer or incantations step that runs: the words get the room, the button shrinks to a circle.
    private var isReading: Bool {
        model.state == .running && (model.mode == .prayer || model.mode == .audio)
    }

    // MARK: Crown

    /// The crown sets the volume on the step's page – not while the water lock holds it, and not while a text-only
    /// prayer scrolls with it.
    private var crownSetsVolume: Bool {
        guard model.hasSound, !model.isWaterLocked, page == .main else { return false }
        if model.mode == .prayer, model.step?.prayer.mode == .text, model.state == .running { return false }
        return true
    }

    /// Wim Hof before the start: the crown turns the rounds (back at a breathing that had been done, "Keep" or
    /// "Again" take the screen instead).
    private var roundsOnScreen: Bool { model.state == .ready && model.mode == .breathing && model.restored?.isDone != true }

    private func refocus() {
        guard page == .main, !model.isFinished else {
            crownOnRounds = false
            crownOnVolume = false
            return
        }
        if roundsOnScreen {
            crownOnRounds = true
        } else if crownSetsVolume {
            crownOnVolume = true
        }
    }

    // MARK: The frame

    /// What the frame shows for the step on screen.
    private var glow: RoutineGlow {
        var g = RoutineGlow()
        g.flash = model.flash
        if model.isFinished {
            g.isFrozen = true
            return g
        }
        guard model.step != nil else { return g }
        switch model.state {
        case .ready:
            break
        case .countdown:
            g.isCalm = false
            g.finalUntil = model.countdownUntil
            g.finalSeconds = 3
        case .running:
            g.isCalm = model.isPaused
            g.isFrozen = model.isPaused
            switch model.mode {
            case .timer, .challenge:
                if model.target > 0 && !model.isOvertime {
                    g.showsProgress = true
                    g.progress = model.progress
                    g.progressLength = Double(model.target)
                    g.progressStart = model.runAnchor
                    g.finalUntil = model.goalDate
                }
                if model.mode == .challenge && model.isOvertime { g.heat = max(0.25, model.stage.fire) }
            case .breathing:
                if let plan = model.plan, let block = model.block {
                    g.breath = RoutineGlow.Breath(plan: plan, block: block, anchor: model.blockAnchor, frozen: model.blockElapsed)
                }
            case .check, .prayer, .audio:
                break
            }
        }
        return g
    }

    // MARK: The step (middle page)

    private func stepScreen(_ step: RoutineStep, look: RoutineLook) -> some View {
        VStack(spacing: 3) {
            header(step)
            Group {
                if typeSize.isAccessibilitySize && model.state == .ready {
                    // Large text: the ready step scrolls instead of being cut – the big number gets a fixed height to
                    // grow into (a scroll view offers none).
                    ScrollView {
                        if model.mode == .timer || model.mode == .challenge || roundsOnScreen {
                            center(step, look: look).frame(height: 130)
                        } else {
                            center(step, look: look).frame(minHeight: 90)
                        }
                    }
                } else {
                    center(step, look: look)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // While "Done!" shows, the next step waits underneath, unseen – one thing at a time.
            .opacity(model.moment == nil ? 1 : 0)
            Group {
                if isBackAtStep {
                    // Back at a step: go on or start over takes the button's place – the clock keeps its size.
                    restoredRow
                } else {
                    mainAction(step)
                }
            }
            // Always-On: the button steps back, the time and the words stay bright.
            .opacity(model.moment != nil ? 0 : (dimmed ? 0.3 : 1))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .overlay(alignment: .top) { topBanner }
        .overlay { momentCard }
        .animation(.easeOut(duration: 0.25), value: model.moment?.id)
        .animation(.easeOut(duration: 0.25), value: model.undoOffer?.id)
        // The crown is Maria's volume here – no need to leave the step for it.
        .focusable(crownSetsVolume && !roundsOnScreen)
        .focused($crownOnVolume)
        .digitalCrownRotation($crownVolume, from: 0.1, through: 1, by: 0.05, sensitivity: .low, isContinuous: false,
                              isHapticFeedbackEnabled: true)
    }

    /// The step's symbol and name, the pulse, and one mark per step below.
    private func header(_ step: RoutineStep) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: step.symbol)
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
                Text(verbatim: step.displayTitle)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                if isReading {
                    // Reading: the words have the room, the time stays small up here.
                    Text(verbatim: model.clockText)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .opacity(0.8)
                        .accessibilityHidden(true)
                }
                pulseBadge
            }
            // The undo banner or the volume sits right here – the name steps aside instead of showing through.
            .opacity(bannerShown ? 0 : 1)
            // A prayer or an incantation on its own has no steps to show – the marks would say nothing.
            if model.steps.count > 1 {
                StepDots(model: model)
            }
        }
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

    private var bannerShown: Bool { showsVolume || (model.undoOffer != nil && !dimmed) }

    /// The volume while the crown turns – or, right after a step ended, the way back to it.
    @ViewBuilder
    private var topBanner: some View {
        if showsVolume {
            VolumeCapsule(level: crownVolume)
                .transition(.opacity)
        } else if let offer = model.undoOffer, !dimmed {
            undoBanner(offer)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func undoBanner(_ offer: WatchRoutineModel.UndoOffer) -> some View {
        Button { model.undo() } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.caption.weight(.bold))
                Text(verbatim: tr("Undo", "Rückgängig"))
                    .font(.footnote.weight(.bold))
                    .fixedSize()
                Text(verbatim: offer.title)
                    .font(.caption2)
                    .opacity(0.85)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(.black.opacity(0.72)))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.cyan, .mint, .yellow, .pink], startPoint: .leading, endPoint: .trailing),
                                            lineWidth: 1.2))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: tr("Undo – back to \(offer.title)", "Rückgängig – zurück zu \(offer.title)")))
    }

    /// The clear end of a step: what was done, with its time – a tap (or a moment) and the next step is there.
    @ViewBuilder
    private var momentCard: some View {
        if let moment = model.moment {
            VStack(spacing: 3) {
                Image(systemName: moment.isDone ? "checkmark" : "forward.end.fill")
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: moment.isDone ? [.mint, .green, .yellow] : [.white, .gray],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                    .accessibilityHidden(true)
                Text(verbatim: moment.title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(verbatim: momentLine(moment))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .opacity(0.85)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(0.9)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LinearGradient(colors: moment.isDone ? [.mint, .green, .yellow, .orange] : [.white.opacity(0.6), .gray],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
            .padding(.top, 30)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
            .onTapGesture { model.dismissMoment() }
            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.scale(scale: 0.85).combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
    }

    private func momentLine(_ moment: WatchRoutineModel.StepMoment) -> String {
        guard moment.isDone else { return tr("Skipped", "Übersprungen") }
        let done = tr("Done", "Erledigt")
        return moment.seconds >= 1 ? "\(done) · \(TimeCode.clock(moment.seconds))" : done
    }

    @ViewBuilder
    private func center(_ step: RoutineStep, look: RoutineLook) -> some View {
        switch model.state {
        case .countdown(let count):
            countdown(count, look: look)
        case .ready:
            ready(step, look: look)
        case .running:
            if isBackAtStep {
                // Back at a step: its time is on the clock – "Resume" or "Restart" sits below, where "Done" was.
                running(step, look: look)
            } else {
                running(step, look: look)
                    .overlay {
                        // Paused: one tap on the word goes on – no need to swipe to the controls for that.
                        if model.isPaused {
                            PausedBadge { model.togglePause() }
                        }
                    }
            }
        }
    }

    private var isBackAtStep: Bool { model.state == .running && model.isPaused && model.restored != nil }

    private var restoredRow: some View {
        HStack(spacing: 6) {
            Button { model.togglePause() } label: {
                FittingLabel(title: tr("Resume", "Weiter"), symbol: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled)
            Button { model.restart() } label: {
                FittingLabel(title: tr("Restart", "Neu"), symbol: "arrow.counterclockwise")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
    }

    // MARK: Before the step

    private func countdown(_ count: Int, look: RoutineLook) -> some View {
        VStack(spacing: 0) {
            HeroDigits(text: "\(count)", fill: look.digits, dimmed: dimmed, label: "\(count)")
            Text(verbatim: countdownCaption)
                .font(.caption2.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .opacity(0.85)
        }
    }

    private var countdownCaption: String {
        switch model.mode {
        case .timer, .challenge:
            return tr("Goal \(TimeCode.clock(Double(model.target)))", "Ziel \(TimeCode.clock(Double(model.target)))")
        case .breathing:
            // Before the breathing: where it is safe, and what to do when you feel dizzy – two short lines.
            return tr("Seated · never in water\nDizzy? Breathe normally.", "Sitzend · nie im Wasser\nSchwindel? Normal atmen.")
        case .check, .prayer, .audio:
            return ""
        }
    }

    /// A clear start: "Ready", the goal as large as the screen allows (or the step's symbol), the record.
    @ViewBuilder
    private func ready(_ step: RoutineStep, look: RoutineLook) -> some View {
        switch model.mode {
        case .timer, .challenge:
            let goal = model.mode == .timer ? model.preferredChoice : step.seconds
            VStack(spacing: 1) {
                readyTag
                HeroDigits(text: TimeCode.clock(Double(goal)), fill: look.digits, dimmed: dimmed,
                           label: tr("Goal \(TimeCode.short(Double(goal)))", "Ziel \(TimeCode.short(Double(goal)))"))
                if model.best > 0 {
                    record
                } else if !step.note.isEmpty && model.mode == .challenge {
                    Text(verbatim: step.note)
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .opacity(0.8)
                }
            }
        case .breathing where model.restored?.isDone != true:
            breathingReady(step, look: look)
        case .breathing, .check, .prayer, .audio:
            ViewThatFits(in: .vertical) {
                readyContent(step, density: .full)
                readyContent(step, density: .compact)
                readyContent(step, density: .minimal)
                ScrollView { readyContent(step, density: .compact) }
            }
        }
    }

    /// "Ready" – or, back at a step that had been done, what it had.
    private var readyTag: some View {
        HStack(spacing: 3) {
            if let old = model.restored, old.isDone {
                Image(systemName: "arrow.uturn.backward")
                Text(verbatim: old.seconds >= 1 ? tr("Was \(TimeCode.clock(old.seconds))", "War \(TimeCode.clock(old.seconds))")
                                                : tr("Was done", "War erledigt"))
            } else {
                Image(systemName: "flag.fill")
                Text(verbatim: tr("Ready", "Bereit"))
            }
        }
        .font(.caption2.weight(.bold))
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Capsule().fill(.black.opacity(0.3)))
        .overlay(Capsule().strokeBorder(LinearGradient(colors: [.yellow, .orange, .pink, .cyan], startPoint: .leading, endPoint: .trailing),
                                        lineWidth: 1))
    }

    /// How much the ready screen shows: everything, without decoration and notes, or just the essentials.
    private enum Density { case full, compact, minimal }

    @ViewBuilder
    private func readyContent(_ step: RoutineStep, density: Density) -> some View {
        let compact = density != .full
        VStack(spacing: 3) {
            if density != .minimal { readyTag }
            switch model.mode {
            case .prayer:
                if !compact {
                    Image(systemName: step.prayer.mode.symbol).font(.system(size: 30, weight: .semibold))
                }
                Text(verbatim: "\(step.prayer.mode.title) · " + tr("\(model.partCount) parts", "\(model.partCount) Teile"))
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            case .audio:
                if !compact {
                    Image(systemName: "waveform").font(.system(size: 30, weight: .semibold))
                }
                Text(verbatim: audioSummary(step))
                    .font(.footnote)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
            case .breathing:
                if !compact {
                    Image(systemName: "wind").font(.system(size: 30, weight: .semibold))
                }
                Text(verbatim: tr("\(model.rounds) rounds · × \(model.breathsPerRound)", "\(model.rounds) Runden · × \(model.breathsPerRound)"))
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            case .check, .timer, .challenge:
                if !compact {
                    Image(systemName: step.symbol)
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [.white, .yellow, .orange], startPoint: .top, endPoint: .bottom))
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

    /// Wim Hof before the start: the rounds as the big number – the crown turns them (− / + too).
    private func breathingReady(_ step: RoutineStep, look: RoutineLook) -> some View {
        VStack(spacing: 1) {
            readyTag
            HStack(spacing: 4) {
                roundButton(-1)
                VStack(spacing: 0) {
                    HeroDigits(text: "\(model.rounds)", fill: look.digits, countsDown: false, dimmed: dimmed,
                               label: model.rounds == 1 ? tr("1 round", "1 Runde") : tr("\(model.rounds) rounds", "\(model.rounds) Runden"))
                    Text(verbatim: model.rounds == 1 ? tr("round", "Runde") : tr("rounds", "Runden"))
                        .font(.caption2)
                        .opacity(0.8)
                }
                .padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: 12).strokeBorder(crownOnRounds ? Color.green : Color.clear, lineWidth: 1.5))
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
                roundButton(1)
            }
            HStack(spacing: 6) {
                Text(verbatim: "× \(model.breathsPerRound) · \(WimHofOptions.paceTitle(step.breathing.secondsPerBreath))")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                record
            }
            .font(.caption2)
        }
    }

    private func roundButton(_ delta: Int) -> some View {
        Button { model.changeRounds(by: delta) } label: { Image(systemName: delta < 0 ? "minus" : "plus") }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .frame(width: 38, height: 38)
            .disabled(delta < 0 ? model.rounds <= 1 : model.rounds >= 10)
            .accessibilityLabel(Text(verbatim: delta < 0 ? tr("One round less", "Eine Runde weniger") : tr("One round more", "Eine Runde mehr")))
    }

    private var roundsBinding: Binding<Double> {
        Binding(get: { Double(model.rounds) }, set: { model.setRounds(Int($0.rounded())) })
    }

    /// Your record for the plank or the cold. The longest breath hold is a plain value – never a record to beat.
    @ViewBuilder
    private var record: some View {
        if model.best > 0 {
            if model.mode == .breathing {
                Text(verbatim: tr("Longest hold \(TimeCode.clock(model.best))", "Längstes Halten \(TimeCode.clock(model.best))"))
                    .font(.caption2)
                    .opacity(0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Label {
                    Text(verbatim: tr("Record \(TimeCode.clock(model.best))", "Rekord \(TimeCode.clock(model.best))"))
                } icon: {
                    Image(systemName: "trophy.fill")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.yellow)
                .lineLimit(1)
            }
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
    private func running(_ step: RoutineStep, look: RoutineLook) -> some View {
        switch model.mode {
        case .check:
            checkClock(step, look: look)
        case .timer, .challenge:
            goalClock(look)
        case .breathing:
            breathing(look)
        case .prayer:
            prayer(step)
        case .audio:
            incantations(look)
        }
    }

    /// Counting up from the step's start – in Always-On the system counts on.
    private var countUp: HeroDigits.Live? { model.runAnchor.map { HeroDigits.Live.up($0, plus: false) } }

    private var elapsedLabel: String {
        tr("\(TimeCode.short(model.elapsed)) so far", "\(TimeCode.short(model.elapsed)) bisher")
    }

    /// A step you just do (water, teeth …): the time it takes, as large as it fits, the note below.
    private func checkClock(_ step: RoutineStep, look: RoutineLook) -> some View {
        VStack(spacing: 2) {
            HeroDigits(text: model.clockText, fill: look.digits, countsDown: false, dimmed: dimmed, live: countUp, label: elapsedLabel)
            if let hint = model.emptyHint {
                Text(verbatim: hint)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !step.note.isEmpty {
                Text(verbatim: step.note)
                    .font(.caption2)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Timer and challenge: the time left as the hero, then the time past the goal – with fire on the plank. In
    /// Always-On the system counts the seconds, so they stay readable with the wrist down.
    private func goalClock(_ look: RoutineLook) -> some View {
        let overtime = model.isOvertime
        let challenge = model.mode == .challenge
        let stage = model.stage
        return VStack(spacing: 1) {
            HeroDigits(text: model.clockText, fill: look.digits, countsDown: !overtime, dimmed: dimmed, live: goalLive,
                       label: goalLabel)
            HStack(spacing: 3) {
                if challenge && overtime {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(LinearGradient(colors: [.yellow, .orange, .red], startPoint: .top, endPoint: .bottom))
                }
                Text(verbatim: goalCaption(stage: stage, challenge: challenge, overtime: overtime))
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }

    private var goalLive: HeroDigits.Live? {
        guard let anchor = model.runAnchor, let goal = model.goalDate else { return nil }
        return model.isOvertime ? HeroDigits.Live.up(goal, plus: true) : HeroDigits.Live.down(anchor...goal)
    }

    private var goalLabel: String {
        if let left = model.secondsLeft { return tr("\(TimeCode.short(Double(left))) left", "noch \(TimeCode.short(Double(left)))") }
        let over = max(0, model.elapsed - Double(model.target))
        return tr("\(TimeCode.short(over)) past the goal", "\(TimeCode.short(over)) über dem Ziel")
    }

    private func goalCaption(stage: ChallengeStage, challenge: Bool, overtime: Bool) -> String {
        let total = TimeCode.clock(model.elapsed.rounded(.down))
        if challenge { return overtime ? "\(stage.headline) · \(total)" : stage.headline }
        if overtime { return "\(RoutineSpeech.done) · \(total)" }
        return tr("of \(TimeCode.clock(Double(model.target)))", "von \(TimeCode.clock(Double(model.target)))")
    }

    /// Wim Hof: the breath count, the hold time or the recovery seconds as the hero – the frame breathes with you.
    private func breathing(_ look: RoutineLook) -> some View {
        let round = model.block?.round ?? 1
        let roundText = tr("Round \(round)/\(model.rounds)", "Runde \(round)/\(model.rounds)")
        return VStack(spacing: 1) {
            switch model.block {
            case .breaths?:
                if let breath = model.breath {
                    HeroDigits(text: "\(breath.number)", fill: look.digits, countsDown: false, dimmed: dimmed,
                               label: tr("Breath \(breath.number) of \(model.breathsPerRound)", "Atemzug \(breath.number) von \(model.breathsPerRound)"))
                    caption("\(breath.phase.title) · \(breath.number)/\(model.breathsPerRound)")
                } else {
                    bigWord(model.line.isEmpty ? BreathPhase.inhale.title : model.line)
                }
            case .retention?:
                HeroDigits(text: TimeCode.clock(model.blockElapsed.rounded(.down)), fill: look.digits, countsDown: false,
                           dimmed: dimmed, live: model.blockAnchor.map { HeroDigits.Live.up($0, plus: false) },
                           label: tr("Holding \(TimeCode.short(model.blockElapsed))", "Halten \(TimeCode.short(model.blockElapsed))"))
                    .contentShape(Rectangle())
                    // Eyes closed: a tap anywhere on the time ends the hold.
                    .onTapGesture { model.breathe() }
                caption(tr("Hold – tap to breathe", "Halten – tippen zum Atmen"))
            case .recovery?:
                if let left = recoveryHoldLeft {
                    HeroDigits(text: "\(left)", fill: look.digits, dimmed: dimmed, label: "\(recoveryWord) \(left)")
                } else {
                    bigWord(recoveryWord)
                }
                caption(recoveryWord)
            case .rest?:
                HeroDigits(text: "\(Int((model.blockRemaining ?? 0).rounded(.up)))", fill: look.digits, dimmed: dimmed,
                           label: tr("Breathe normally", "Normal atmen"))
                caption(tr("Breathe normally", "Normal atmen"))
            case nil:
                EmptyView()
            }
            Text(verbatim: roundText)
                .font(.caption2.monospacedDigit())
                .opacity(0.8)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func bigWord(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(.title2, design: .rounded).weight(.heavy))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    /// The prayer part: title with posture and repeats, then the text – all of it scrolls (with the crown in a
    /// text-only prayer), so on the smallest watch the words get the room between the title and the small button row.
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
                                    .foregroundStyle(LinearGradient(colors: [.white, Color(hue: 0.12, saturation: 0.35, brightness: 1)],
                                                                    startPoint: .top, endPoint: .bottom))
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

    /// Incantations: the recording playing (its time as the hero) or the affirmation spoken right now.
    @ViewBuilder
    private func incantations(_ look: RoutineLook) -> some View {
        switch model.audioItem {
        case .file(let title, _)?:
            VStack(spacing: 2) {
                HeroDigits(text: model.clockText, fill: look.digits, countsDown: false, dimmed: dimmed, live: countUp, label: elapsedLabel)
                Label {
                    Text(verbatim: title.isEmpty ? tr("Recording", "Aufnahme") : title)
                } icon: {
                    Image(systemName: "waveform")
                }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        case .line(let text)?:
            Text(verbatim: text)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(LinearGradient(colors: look.digits, startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case nil:
            EmptyView()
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
        if let old = model.restored, old.isDone {
            // Back at a step that waits again (breathing, a prayer, incantations, a finished shower): keep what it
            // was, or do it again.
            Button { model.keepRestored() } label: {
                FittingLabel(title: tr("Keep", "Behalten"), symbol: "checkmark")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            Button { model.begin() } label: {
                FittingLabel(title: tr("Again", "Nochmal"), symbol: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .handGestureShortcut(.primaryAction, isEnabled: doubleTapEnabled)
        } else if model.mode == .timer && model.choices.count > 1 {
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

    // MARK: All done (the last step by a tap)

    /// A few seconds before the summary: the last step can still be taken back.
    private var wrapUp: some View {
        VStack(spacing: 4) {
            Spacer(minLength: 0)
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [.yellow, .orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                .accessibilityHidden(true)
            Text(verbatim: tr("All steps done", "Alle Schritte geschafft"))
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let last = model.results.last {
                Text(verbatim: "\(last.title) · " + (last.isDone ? TimeCode.clock(last.seconds) : tr("skipped", "übersprungen")))
                    .font(.caption2.monospacedDigit())
                    .opacity(0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button { model.undo() } label: {
                    FittingLabel(title: tr("Undo", "Rückgängig"), symbol: "arrow.uturn.backward")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                Button { model.finishNow() } label: {
                    FittingLabel(title: tr("Finish", "Fertig"), symbol: "checkmark")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.green)
                .handGestureShortcut(.primaryAction)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
    }

    // MARK: Controls (left page)

    /// The control besides End, Pause, Back and Skip: what the big button does not do on its own.
    private enum ExtraControl { case done, finishNow, none }

    private func extraControl(_ step: RoutineStep) -> ExtraControl {
        let running = model.state == .running
        if running && model.isHolding { return .done }
        if isReading { return .finishNow }
        if model.state == .ready && model.mode == .check && model.emptyHint == nil { return .done }
        return .none
    }

    /// End and pause, back and skip – then "Done" or "Finish now" where the big button does something else, the water
    /// lock, Mute or Restart in the cells left, and Maria's volume below. Big targets in the same places as in a
    /// session, the way the Workout app has them. A prayer or an incantation on its own has no step to skip.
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
        let multi = model.steps.count > 1
        if multi || model.canGoBack {
            controls.append(WatchRunControlItem(id: "back", title: multi ? tr("Back", "Zurück") : tr("Part back", "Teil zurück"),
                                                symbol: "backward.end.fill", tint: Color(hue: 0.75, saturation: 0.45, brightness: 1),
                                                isEnabled: model.canGoBack) {
                model.back()
                showStep()
            })
        }
        if multi {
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
        var restart: [WatchRunControlItem] = []
        if model.state == .running && !isReading && model.elapsed >= 3 {
            restart.append(WatchRunControlItem(id: "restart", title: tr("Restart", "Neu starten"), symbol: "arrow.counterclockwise",
                                               tint: .orange) {
                model.restart()
                showStep()
            })
        }
        // While reading, muting is what you need; otherwise the water lock (the shower) comes first.
        for item in (isReading ? mute + water : water + mute) + restart where controls.count < 6 {
            controls.append(item)
        }
        return WatchRunControlsPage(controls: controls, volume: model.hasSound ? $crownVolume : nil)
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
                    if model.steps.count > 1 {
                        Text(verbatim: tr("Tap a finished step to go back to it.", "Tippe auf einen erledigten Schritt, um zurückzugehen."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 2)
                        ForEach(Array(model.steps.enumerated()), id: \.offset) { i, step in
                            sequenceRow(i, step: step)
                                .id(i)
                        }
                    } else if model.mode == .prayer, let step = model.step {
                        ForEach(Array(step.prayer.parts.enumerated()), id: \.offset) { i, part in
                            partRow(i, title: Self.partTitle(part, number: i + 1))
                                .id(i)
                        }
                    } else {
                        ForEach(Array(model.audioItems.enumerated()), id: \.offset) { i, item in
                            partRow(i, title: Self.itemTitle(item))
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

    /// A step of the routine: a finished or skipped one goes back to it with a tap (its time comes back with it).
    @ViewBuilder
    private func sequenceRow(_ i: Int, step: RoutineStep) -> some View {
        let dot = model.dot(i)
        let result = i < model.results.count ? model.results[i] : nil
        // A step done before you went back to an earlier one shows what it had – it comes back with it.
        let earlier = result ?? model.parked[i]
        let detail = earlier.map { $0.isDone && $0.seconds >= 1 ? TimeCode.clock($0.seconds) : "" } ?? TimeCode.minutes(step.estimatedSeconds)
        let row = WatchSequenceRow(symbol: step.symbol, number: i + 1, title: step.displayTitle,
                                   detail: detail.isEmpty ? nil : detail, dot: dot, canReturn: result != nil)
        if result != nil {
            Button { returnTo(i) } label: { row.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint(Text(verbatim: tr("Goes back to this step", "Geht zu diesem Schritt zurück")))
        } else {
            row
        }
    }

    /// A part of a prayer or incantation on its own: one already read goes back to it with a tap.
    @ViewBuilder
    private func partRow(_ i: Int, title: String) -> some View {
        let current = model.currentPart
        let dot = partDot(i, of: current)
        let row = WatchSequenceRow(symbol: nil, number: i + 1, title: title, detail: nil, dot: dot,
                                   canReturn: dot == .done && model.canGoBack)
        if dot == .done && model.state == .running && !model.isPaused {
            Button { model.goToPart(i); showStep() } label: { row.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            row
        }
    }

    private func returnTo(_ i: Int) {
        // The step on screen has run a while – its time would be dropped, so ask first.
        if model.state == .running && model.elapsed >= 10 {
            backTarget = i
        } else {
            goBack(to: i)
        }
    }

    private func goBack(to i: Int) {
        model.goBack(to: i)
        showStep()
    }

    private var asksToGoBack: Binding<Bool> {
        Binding(get: { backTarget != nil }, set: { if !$0 { backTarget = nil } })
    }

    private var backQuestion: String {
        guard let i = backTarget, model.steps.indices.contains(i) else { return "" }
        let title = model.steps[i].displayTitle
        return tr("Back to \(title)?", "Zurück zu \(title)?")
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
}

/// One mark per step: done (green), skipped (outlined), the current one (wide, warm) and the ones ahead.
private struct StepDots: View {
    let model: WatchRoutineModel

    var body: some View {
        let count = model.steps.count
        let width: CGFloat = count > 10 ? 6 : 10
        let height: CGFloat = count > 10 ? 3 : 4
        HStack(spacing: count > 10 ? 2 : 3) {
            ForEach(0..<count, id: \.self) { i in
                switch model.dot(i) {
                case .done:
                    Capsule().fill(LinearGradient(colors: [.mint, .green], startPoint: .leading, endPoint: .trailing))
                        .frame(width: width, height: height)
                case .skipped:
                    Capsule().strokeBorder(.white.opacity(0.6), lineWidth: 1).frame(width: width, height: height)
                case .current:
                    Capsule().fill(LinearGradient(colors: [.white, .yellow, .orange], startPoint: .leading, endPoint: .trailing))
                        .frame(width: width * 2.4, height: height + 1)
                case .upcoming:
                    Capsule().fill(.white.opacity(0.28)).frame(width: width, height: height)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tr("Step \(min(model.index, count - 1) + 1) of \(count)",
                                              "Schritt \(min(model.index, count - 1) + 1) von \(count)")))
    }
}

/// One line of a run's sequence: the step's symbol (or number) tinted by its state – done green, skipped faint, the
/// one running now bold behind a green bar. One line each, so nothing wraps on 40 mm. A step you can go back to shows
/// a small return arrow.
struct WatchSequenceRow: View {
    let symbol: String?
    let number: Int
    let title: String
    let detail: String?
    let dot: WatchRoutineModel.Dot
    var canReturn = false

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
            if canReturn {
                Image(systemName: "arrow.uturn.backward")
                    .font(.caption2.weight(.semibold))
                    .opacity(0.7)
                    .accessibilityHidden(true)
            }
        }
        .opacity(dot == .skipped ? 0.5 : dot == .done ? 0.85 : 1)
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
