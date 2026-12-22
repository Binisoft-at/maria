import SwiftUI
import SwiftData
import MariaCore

/// The morning routine, a prayer or an incantation, full screen – in the same grammar as the player: minimize · title ·
/// options on top, the steps, the current step big in the middle, one primary control with a glass group, End.
/// Starting is instant (the first step begins on its own); the chevron leaves the routine running in the mini player.
///
/// Performance: the screen itself reads only what changes rarely (step, state, caption). Clocks, rings, the dial,
/// the strip and the breathing orb are leaf views that redraw once a second or inside their own TimelineView.
struct RoutineView: View {
    @Bindable var model: RoutineRunModel
    @Environment(AppModel.self) private var app
    @State private var showEndConfirm = false
    @State private var shownVoiceNote: String?
    @State private var leftOutNoteShown = false

    private var palette: Palette {
        if model.phase == .finished { return .dawn }
        return model.currentStep?.effect.palette ?? .dawn
    }

    var body: some View {
        ZStack {
            RoutineBackdrop(model: model)
            if model.phase == .finished, let run = model.run {
                RoutineSummaryView(model: model, run: run)
                    .transition(.opacity)
            } else if model.isEmptyRoutine {
                emptyRoutine
            } else if let progress = model.voiceProgress {
                voicePreparation(progress)
                    .transition(.opacity)
            } else if let step = model.currentStep {
                running(step)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .animation(.easeInOut(duration: 0.45), value: model.index)
        .animation(.easeInOut(duration: 0.6), value: model.phase)
        .confirmationDialog(Text(verbatim: model.routine.endQuestion), isPresented: $showEndConfirm, titleVisibility: .visible) {
            Button { model.finish(save: true) } label: { Text(verbatim: tr("End and save", "Beenden und speichern")) }
            Button(role: .destructive) { app.closeRoutine() } label: { Text(verbatim: tr("End without saving", "Beenden ohne Speichern")) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Keep going", "Weitermachen")) }
        } message: {
            Text(verbatim: endMessage)
        }
        .onChange(of: model.voiceNote) { _, note in
            // A line that couldn't be made: said once, quietly, then gone.
            guard let note else { return }
            withAnimation(.snappy) { shownVoiceNote = note }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                withAnimation(.easeOut) { shownVoiceNote = nil }
            }
        }
        // Steps with nothing to play are left out: a quiet note with "Add" for the first seconds, then the menu.
        .task(id: model.leftOut.count) {
            guard !model.leftOut.isEmpty, model.phase == .running, !model.isEmptyRoutine else {
                leftOutNoteShown = false
                return
            }
            withAnimation(.snappy) { leftOutNoteShown = true }
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if !Task.isCancelled { withAnimation(.easeOut) { leftOutNoteShown = false } }
        }
        // Back from adding a prayer's text (or incantations): the step joins the ones still ahead.
        .onAppear { model.adoptAddedContent() }
        .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in model.adoptAddedContent() }
        .animation(.easeInOut(duration: 0.4), value: model.voiceProgress == nil)
        .background(keyboardShortcuts)
        .interactiveDismissDisabled()
        #if os(iOS)
        .persistentSystemOverlays(.hidden)
        #endif
    }

    private var endTitle: String { model.routine.endTitle }

    /// Read when the dialog opens – not tied to the once-a-second clock, so the screen doesn't redraw with it.
    private var endMessage: String {
        let done = model.results.filter(\.isDone).count
        if done == 0 && model.activeSecondsNow < 30 {
            return tr("Nothing is saved yet – no step done and under 30 seconds.", "Noch wird nichts gespeichert – kein Schritt erledigt und unter 30 Sekunden.")
        }
        if model.routine.isPrayer {
            return tr("Saved, the prayer counts for your streak.", "Gespeichert zählt das Gebet für deine Serie.")
        }
        if model.routine.isIncantation {
            return tr("Saved, it counts for its streak.", "Gespeichert zählt sie für ihre Serie.")
        }
        return tr("\(done) of \(model.steps.count) steps done. Saved, the morning counts for your streak.",
                  "\(done) von \(model.steps.count) Schritten erledigt. Gespeichert zählt der Morgen für deine Serie.")
    }

    /// "Add" on a left-out step: the routine keeps running in the mini player while you add the text.
    private func addLeftOut() {
        let route = model.leftOutRoute
        withAnimation { leftOutNoteShown = false }
        app.minimizeRoutine()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            app.present(route)
        }
    }

    // MARK: Running

    private func running(_ step: RoutineStep) -> some View {
        VStack(spacing: 0) {
            topBar
            notes
            // A prayer on its own has one step – its parts show the progress.
            if model.steps.count > 1 {
                RoutineStripLeaf(model: model)
                    .padding(.top, 12)
                    .frame(maxWidth: 620)
            }
            Spacer(minLength: 8)
            header(step)
            Spacer(minLength: 8)
            center(step)
                .frame(maxWidth: 620)
            Spacer(minLength: 8)
            captionLine(step)
            RoutineControls(model: model, palette: palette) { showEndConfirm = true }
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var topBar: some View {
        SessionTopBar(
            leadingSymbol: "chevron.down",
            leadingLabel: String(localized: "Minimize"),
            leadingAction: { app.minimizeRoutine() },
            center: {
                VStack(spacing: 2) {
                    Text(verbatim: model.routine.displayTitle)
                        .eyebrowStyle()
                        .opacity(0.85)
                        .lineLimit(1)
                    RoutineClockLabel(model: model)
                }
                .accessibilityElement(children: .combine)
            },
            trailing: { optionsMenu }
        )
    }

    private var optionsMenu: some View {
        Menu {
            Button { model.togglePause() } label: {
                Label { Text(verbatim: model.isPaused ? tr("Resume", "Fortsetzen") : tr("Pause", "Pause")) } icon: {
                    Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                }
            }
            Button { model.skip() } label: {
                Label { Text(verbatim: tr("Skip step", "Schritt überspringen")) } icon: { Image(systemName: "forward.end.fill") }
            }
            // Tapped "Done" or skipped by mistake: back to the step before.
            if model.steps.count > 1 {
                Button { model.previousStep() } label: {
                    Label { Text(verbatim: tr("Previous step", "Vorheriger Schritt")) } icon: { Image(systemName: "backward.end.fill") }
                }
                .disabled(!model.canGoBack)
            }
            if !model.leftOut.isEmpty {
                Divider()
                ForEach(model.leftOut, id: \.id) { step in
                    Button { addLeftOut() } label: {
                        Label { Text(verbatim: tr("Add “\(step.displayTitle)”", "„\(step.displayTitle)“ hinzufügen")) } icon: { Image(systemName: "plus") }
                    }
                }
            }
            Divider()
            Button(role: .destructive) { showEndConfirm = true } label: {
                Label { Text(verbatim: endTitle) } icon: { Image(systemName: "stop.fill") }
            }
        } label: {
            SessionMenuLabel(symbol: "ellipsis")
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text(verbatim: tr("Routine options", "Routine-Optionen")))
    }

    @ViewBuilder
    private var notes: some View {
        let showsVoiceNote = shownVoiceNote != nil
        let showsLeftOut = leftOutNoteShown && !model.leftOut.isEmpty
        if showsVoiceNote || showsLeftOut {
            VStack(spacing: 8) {
                if let note = shownVoiceNote {
                    SessionNote(text: note, symbol: "waveform")
                }
                if showsLeftOut {
                    SessionNote(text: model.leftOutText, symbol: "text.badge.plus",
                                actionTitle: tr("Add", "Hinzufügen"), action: { addLeftOut() })
                }
            }
            .padding(.top, 10)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: Header

    private func header(_ step: RoutineStep) -> some View {
        let showsNote = !step.note.isEmpty && (model.stepState != .running || step.kind == .check)
        return VStack(spacing: 8) {
            if model.steps.count > 1 {
                Text(verbatim: tr("Step \(model.index + 1) of \(model.steps.count)", "Schritt \(model.index + 1) von \(model.steps.count)"))
                    .eyebrowStyle()
                    .opacity(0.75)
            }
            HStack(spacing: 12) {
                Image(systemName: step.symbol)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .glassEffect(.clear, in: .circle)
                    .accessibilityHidden(true)
                Text(verbatim: step.displayTitle)
                    .sessionDisplay(32, relativeTo: .largeTitle, maxScale: 1.3)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if showsNote {
                Text(verbatim: step.note)
                    .font(.system(.body, design: .serif))
                    .italic()
                    .multilineTextAlignment(.center)
                    .opacity(0.82)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .id(step.id)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
    }

    // MARK: Center

    private func center(_ step: RoutineStep) -> some View {
        ZStack {
            switch model.stepState {
            case .ready:
                RoutineReadyPanel(model: model, step: step)
            case .countdown(let n):
                VStack(spacing: 18) {
                    SessionCountdownView(label: tr("Get ready", "Bereit machen"), value: n) { model.skipCountdown() }
                    // The length can still change while counting down.
                    if step.kind == .timer {
                        RoutineTimerChoices(model: model, step: step)
                    }
                }
            case .running:
                runningPanel(step)
            }
            if model.isPaused {
                Label { Text(verbatim: tr("Paused", "Pausiert")) } icon: { Image(systemName: "pause.fill") }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
            }
        }
        .id("\(step.id)-center")
        .transition(.opacity)
    }

    @ViewBuilder
    private func runningPanel(_ step: RoutineStep) -> some View {
        switch step.kind {
        case .check:
            RoutineCheckPanel(model: model, step: step)
        case .timer:
            RoutineTimerPanel(model: model, step: step)
        case .challenge:
            RoutineChallengePanel(model: model, step: step)
        case .breathing:
            RoutineBreathingPanel(model: model, step: step)
        case .prayer:
            RoutinePrayerPanel(model: model, step: step)
        case .audio:
            RoutineAudioPanel(model: model, step: step)
        }
    }

    // MARK: Caption

    @ViewBuilder
    private func captionLine(_ step: RoutineStep) -> some View {
        let shows = (step.kind == .timer || step.kind == .challenge) && model.stepState == .running && !model.caption.isEmpty
        Text(verbatim: shows ? model.caption : " ")
            .font(.system(.title3, design: .serif))
            .italic()
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .opacity(shows ? 0.9 : 0)
            .id(model.caption)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.5), value: model.caption)
            .padding(.bottom, 14)
            .accessibilityHidden(!shows)
    }

    // MARK: Voice before the start

    /// The voice is being made for lines it hasn't spoken yet – a prayer read for the first time, a line you edited.
    private func voicePreparation(_ progress: Double) -> some View {
        let choice = VoiceChoice(rawValue: app.voice.setup.defaultChoice.rawValue) ?? .primary
        let preparing = tr("Preparing \(app.voice.displayName(for: choice))", "\(app.voice.displayName(for: choice)) wird vorbereitet")
        return VStack(spacing: 0) {
            // Nothing has started yet: X just closes.
            SessionTopBar(
                leadingSymbol: "xmark",
                leadingLabel: tr("Close", "Schließen"),
                leadingAction: { app.closeRoutine() },
                center: { SessionTitle(eyebrow: model.routine.displayTitle) },
                trailing: { EmptyView() }
            )
            Spacer()
            VStack(spacing: 20) {
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 3)
                    Circle().trim(from: 0, to: progress)
                        .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut, value: progress)
                    Image(systemName: "waveform")
                        .font(.title)
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                }
                .frame(width: 110, height: 110)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: preparing))
                .accessibilityValue(Text(verbatim: "\(Int(progress * 100)) %"))
                VStack(spacing: 6) {
                    Text(verbatim: preparing)
                        .sessionDisplay(26, relativeTo: .title2, weight: .regular)
                        .multilineTextAlignment(.center)
                        .accessibilityHidden(true)
                    Text(verbatim: tr("Only the first time – then it speaks offline and on your watch too.",
                                      "Nur beim ersten Mal – danach spricht die Stimme auch offline und auf der Watch."))
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .opacity(0.75)
                }
            }
            .frame(maxWidth: 420)
            Spacer()
            VStack(spacing: 10) {
                SessionPrimaryButton(title: tr("Start now", "Jetzt starten"), symbol: "play.fill", tint: palette.middle) {
                    model.startWithoutWaiting()
                }
                Text(verbatim: tr("Lines that aren’t ready yet use the Apple voice.", "Noch nicht fertige Sätze spricht die Apple-Stimme."))
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .opacity(0.6)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: Nothing to play

    /// No step with something to play: say why, and "Add" goes straight to where the content is added.
    private var emptyRoutine: some View {
        let noneOn = model.leftOut.isEmpty
        let title: String
        let message: String
        if noneOn {
            title = tr("No steps switched on", "Keine Schritte eingeschaltet")
            message = tr("Switch steps on in the editor – then your morning can start.", "Schalte im Editor Schritte ein – dann kann dein Morgen starten.")
        } else if model.routine.isPrayer {
            title = tr("No prayer text yet", "Noch kein Gebetstext")
            message = tr("Add the text of “\(model.routine.displayTitle)” – then it can be read to you or shown here.",
                         "Füge den Text von „\(model.routine.displayTitle)“ hinzu – dann wird er vorgelesen oder hier gezeigt.")
        } else {
            title = tr("Nothing to play yet", "Noch nichts zum Abspielen")
            message = tr("Add affirmations, a recording or music – then it can start.",
                         "Füge Affirmationen, eine Aufnahme oder Musik hinzu – dann kann es losgehen.")
        }
        let route: SheetRoute = noneOn ? .routineEditor : model.leftOutRoute
        return VStack(spacing: 0) {
            SessionTopBar(
                leadingSymbol: "xmark",
                leadingLabel: tr("Close", "Schließen"),
                leadingAction: { app.closeRoutine() },
                center: { SessionTitle(eyebrow: model.routine.displayTitle) },
                trailing: { EmptyView() }
            )
            Spacer()
            VStack(spacing: 16) {
                Image(systemName: noneOn ? "sunrise" : (model.routine.isPrayer ? "text.book.closed" : "waveform"))
                    .font(.system(size: 54, weight: .light))
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .sessionDisplay(30, relativeTo: .title)
                    .multilineTextAlignment(.center)
                Text(verbatim: message)
                    .font(.system(.body, design: .serif))
                    .multilineTextAlignment(.center)
                    .opacity(0.8)
            }
            .frame(maxWidth: 440)
            Spacer()
            SessionPrimaryButton(title: noneOn ? tr("Edit", "Bearbeiten") : tr("Add", "Hinzufügen"),
                                 symbol: noneOn ? "slider.horizontal.3" : "plus", tint: Palette.dawn.middle) {
                app.closeRoutine(then: route)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: Keys

    /// Space pauses, → skips, ← goes back a step, Return is the big button, Esc minimizes (Mac and iPad keyboards).
    /// Only while the routine runs – on the summary, space and arrows belong to the note field.
    private var keyboardShortcuts: some View {
        let action = model.primaryAction
        let isRunning = model.phase == .running && model.hasStarted && model.voiceProgress == nil
        return ZStack {
            if isRunning {
                Button("") { model.togglePause() }.keyboardShortcut(.space, modifiers: [])
                Button("") { model.skip() }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { model.previousStep() }.keyboardShortcut(.leftArrow, modifiers: [])
                if action != .none && action != .breathe {
                    Button("") { model.primary() }.keyboardShortcut(.defaultAction)
                }
            }
            Button("") {
                if isRunning { app.minimizeRoutine() } else { app.closeRoutine() }
            }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}

// MARK: - Left-out steps

extension RoutineRunModel {
    /// Where a left-out step gets its content: the prayer list for prayers (also a morning prayer linked to it),
    /// the incantation list, otherwise the routine editor.
    func addRoute(for step: RoutineStep?) -> SheetRoute {
        if routine.isPrayer || (step?.kind == .prayer && step?.prayer.isLinked == true) { return .prayers }
        if routine.isIncantation { return .incantations }
        return .routineEditor
    }

    var leftOutRoute: SheetRoute { addRoute(for: leftOut.first) }

    /// "“Prayer” has nothing to play yet – left out."
    var leftOutText: String {
        guard let first = leftOut.first else { return "" }
        if leftOut.count == 1 {
            return first.kind == .prayer
                ? tr("“\(first.displayTitle)” has no text yet – left out for now.", "„\(first.displayTitle)“ hat noch keinen Text – diesmal ausgelassen.")
                : tr("“\(first.displayTitle)” has nothing to play yet – left out for now.", "„\(first.displayTitle)“ hat noch nichts zum Abspielen – diesmal ausgelassen.")
        }
        return tr("\(leftOut.count) steps have nothing to play yet – left out for now.",
                  "\(leftOut.count) Schritte haben noch keinen Inhalt – diesmal ausgelassen.")
    }
}

// MARK: - Leaf views

/// The sky behind the step – the plank's own backdrop while it runs.
private struct RoutineBackdrop: View {
    let model: RoutineRunModel

    var body: some View {
        let palette = model.phase == .finished ? Palette.dawn : (model.currentStep?.effect.palette ?? .dawn)
        let isChallenge = model.phase == .running && model.currentStep?.kind == .challenge
        ZStack {
            if isChallenge {
                ChallengeBackdrop(elapsed: model.stepState == .running ? model.stepElapsed : 0,
                                  target: Double(model.target),
                                  animated: !model.isPaused)
                    .transition(.opacity)
            } else {
                ZStack {
                    MariaBackdrop(palette: palette, animated: !model.isPaused, energy: model.phase == .finished ? 0.4 : 0.7)
                        .id(palette)
                        .transition(.opacity)
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.45), location: 0),
                            .init(color: .black.opacity(0.12), location: 0.35),
                            .init(color: .black.opacity(0.18), location: 0.65),
                            .init(color: .black.opacity(0.6), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .ignoresSafeArea()
                }
                .animation(.easeInOut(duration: 1.2), value: palette)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The routine's total time in the top bar – once a second.
private struct RoutineClockLabel: View {
    let model: RoutineRunModel

    var body: some View {
        Text(verbatim: TimeCode.clock(model.totalElapsed))
            .font(.timer(13, weight: .medium))
            .monospacedDigit()
            .opacity(0.7)
    }
}

/// The strip of steps with the current one filling up.
private struct RoutineStripLeaf: View {
    let model: RoutineRunModel

    var body: some View {
        RoutineStepStrip(steps: model.steps, currentIndex: model.index,
                         statuses: model.steps.indices.map { model.status(of: $0) },
                         progress: model.stepProgress)
    }
}

/// Skip · the big button · pause, and End underneath.
private struct RoutineControls: View {
    let model: RoutineRunModel
    let palette: Palette
    let onEnd: () -> Void

    var body: some View {
        let action = model.primaryAction
        // Holding the breath: the big "Breathe" button sits in the middle.
        let showsPrimary = action != .none && action != .breathe
        let isChallenge = model.phase == .running && model.currentStep?.kind == .challenge
        let tint = isChallenge
            ? ChallengeStage.at(model.stepState == .running ? model.stepElapsed : 0, target: Double(model.target)).primary.color
            : palette.middle
        VStack(spacing: 14) {
            SessionControlGroup {
                SessionIconButton(symbol: "forward.end.fill", label: tr("Skip step", "Schritt überspringen"), diameter: 56, font: .title3) {
                    model.skip()
                }
            } primary: {
                SessionPrimaryButton(title: action.title, symbol: action.symbol, tint: tint) { model.primary() }
                    .opacity(showsPrimary ? 1 : 0)
                    .allowsHitTesting(showsPrimary)
                    .accessibilityHidden(!showsPrimary)
            } trailing: {
                SessionIconButton(symbol: model.isPaused ? "play.fill" : "pause.fill",
                                  label: model.isPaused ? tr("Resume", "Fortsetzen") : tr("Pause", "Pause"),
                                  diameter: 56, font: .title3) {
                    model.togglePause()
                }
            }
            SessionEndButton(title: model.routine.endTitle, action: onEnd)
        }
    }
}

/// Before a step starts (after "Previous step", a pause during the countdown, or the next step of a morning).
private struct RoutineReadyPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        switch step.kind {
        case .timer:
            VStack(spacing: 18) {
                Text(verbatim: TimeCode.clock(Double(model.chosenTarget)))
                    .sessionTimer(88, weight: .thin, maxScale: 1.15)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: model.chosenTarget)
                RoutineTimerChoices(model: model, step: step)
                Text(verbatim: step.autoFinish
                     ? tr("Ends by itself – no tapping with wet hands.", "Endet von selbst – kein Tippen mit nassen Händen.")
                     : tr("Keeps counting past the goal until you tap Done.", "Läuft nach dem Ziel weiter, bis du auf Erledigt tippst."))
                    .font(.system(.subheadline, design: .serif))
                    .multilineTextAlignment(.center)
                    .opacity(0.8)
            }
        case .challenge:
            VStack(spacing: 12) {
                Text(verbatim: tr("Goal", "Ziel")).eyebrowStyle().opacity(0.75)
                Text(verbatim: TimeCode.clock(Double(step.seconds)))
                    .sessionTimer(88, weight: .thin, maxScale: 1.15)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(verbatim: tr("The clock keeps running past it – every second counts.", "Die Uhr läuft danach weiter – jede Sekunde zählt."))
                    .font(.system(.subheadline, design: .serif))
                    .multilineTextAlignment(.center)
                    .opacity(0.8)
                if model.records.plank > 0 && step.effect == .plank {
                    MetaPill(text: tr("Best \(TimeCode.clock(model.records.plank))", "Rekord \(TimeCode.clock(model.records.plank))"), symbol: "trophy.fill")
                }
            }
        case .breathing:
            let o = step.breathing
            VStack(spacing: 16) {
                BreathOrb(scale: 0.7, palette: .ocean, size: 200)
                    .overlay {
                        Text(verbatim: "\(o.rounds) × \(o.breaths)")
                            .sessionTimer(34, relativeTo: .title, weight: .semibold)
                    }
                Text(verbatim: tr("\(o.rounds) rounds · \(o.breaths) breaths · \(WimHofOptions.paceTitle(o.secondsPerBreath))",
                                  "\(o.rounds) Runden · \(o.breaths) Atemzüge · \(WimHofOptions.paceTitle(o.secondsPerBreath))"))
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
                Label { Text(verbatim: tr("Sit or lie down – never in water or while driving.", "Im Sitzen oder Liegen – nie im Wasser oder am Steuer."))
                } icon: { Image(systemName: "exclamationmark.shield") }
                    .font(.footnote)
                    .opacity(0.75)
            }
        case .prayer:
            VStack(spacing: 14) {
                Image(systemName: step.prayer.mode.symbol)
                    .font(.system(size: 40, weight: .light))
                    .frame(width: 96, height: 96)
                    .glassEffect(.clear, in: .circle)
                    .accessibilityHidden(true)
                Text(verbatim: step.prayer.mode.title)
                    .sessionDisplay(26, relativeTo: .title2)
                Text(verbatim: tr("\(step.prayer.parts.count) parts · about \(TimeCode.minutes(step.prayer.totalSeconds))",
                                  "\(step.prayer.parts.count) Teile · ca. \(TimeCode.minutes(step.prayer.totalSeconds))"))
                    .font(.subheadline)
                    .opacity(0.8)
                if let first = step.prayer.parts.first, !first.posture.isEmpty {
                    MetaPill(text: first.posture, symbol: "figure.stand")
                }
            }
        case .audio:
            VStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .light))
                    .frame(width: 96, height: 96)
                    .glassEffect(.clear, in: .circle)
                    .accessibilityHidden(true)
                Text(verbatim: Self.audioSummary(step.affirmations))
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
                if step.music.isOn {
                    MetaPill(text: step.music.displayTitle, symbol: "music.note")
                        .lineLimit(1)
                }
            }
        case .check:
            RoutinePulse(symbol: step.symbol, tint: step.effect.palette.middle, animated: false)
        }
    }

    static func audioSummary(_ a: AffirmationOptions) -> String {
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

/// The quick lengths of a timer – in one row, or wrapped at large text sizes.
private struct RoutineTimerChoices: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        let choices = Array(Set(step.quickSeconds + [step.seconds])).filter { $0 > 0 }.sorted()
        if choices.count > 1 {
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
                       tint: step.effect.palette.middle) {
                model.selectTarget(seconds)
            }
        }
    }
}

/// Water, teeth: Maria keeps the time until you tick it off.
private struct RoutineCheckPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        VStack(spacing: 14) {
            RoutinePulse(symbol: step.symbol, tint: step.effect.palette.middle, animated: !model.isPaused)
            Text(verbatim: TimeCode.clock(model.stepElapsed))
                .sessionTimer(44, relativeTo: .title, weight: .light)
                .contentTransition(.numericText())
            Text(verbatim: tr("Maria keeps the time – tap Done when you’re finished.", "Maria misst die Zeit – tipp auf Erledigt, wenn du fertig bist."))
                .font(.system(.subheadline, design: .serif))
                .multilineTextAlignment(.center)
                .opacity(0.75)
        }
    }
}

/// A timer's ring – once a second, gliding in between.
private struct RoutineTimerPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        RoutineTimerRing(elapsed: model.stepElapsed, target: Double(model.target), tint: step.effect.palette.bottom)
    }
}

/// The plank: its dial, the stages' headlines and the record.
private struct RoutineChallengePanel: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        let elapsed = model.stepElapsed
        let target = Double(model.target)
        let stage = ChallengeStage.at(elapsed, target: target)
        let best = step.effect == .plank ? model.records.plank : 0
        VStack(spacing: 14) {
            Text(verbatim: stage.headline)
                .sessionDisplay(stage.isOvertime ? 34 : 28, relativeTo: .title, maxScale: 1.3)
                .multilineTextAlignment(.center)
                .shadow(color: stage.isOvertime ? .orange.opacity(0.8) : .clear, radius: stage.isOvertime ? 12 : 0)
                .id(stage.headline)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .animation(.spring(duration: 0.5), value: stage.headline)
            ZStack {
                ChallengeDial(elapsed: elapsed, target: target, size: 270)
                VStack(spacing: 4) {
                    if stage.isOvertime {
                        Text(verbatim: TimeCode.clock(elapsed))
                            .sessionTimer(66, weight: .semibold, maxScale: 1.1)
                            .contentTransition(.numericText())
                        Text(verbatim: "+" + TimeCode.clock(elapsed - target))
                            .sessionTimer(22, relativeTo: .title2, weight: .semibold)
                            .foregroundStyle(Color(hue: 0.12, saturation: 0.75, brightness: 1))
                    } else {
                        Text(verbatim: TimeCode.clock((target - elapsed).rounded(.up)))
                            .sessionTimer(70, weight: .thin, maxScale: 1.1)
                            .contentTransition(.numericText(countsDown: true))
                        Text(verbatim: tr("of \(TimeCode.clock(target))", "von \(TimeCode.clock(target))"))
                            .font(.subheadline)
                            .opacity(0.7)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 30)
                .accessibilityElement(children: .combine)
            }
            if best > 0 {
                let isRecord = elapsed > best
                MetaPill(text: isRecord ? tr("New record!", "Neuer Rekord!") : tr("Best \(TimeCode.clock(best))", "Rekord \(TimeCode.clock(best))"),
                         symbol: isRecord ? "trophy.fill" : "trophy")
                    .animation(.snappy, value: isRecord)
            }
        }
    }
}

/// Wim Hof: breaths, the hold, the recovery breath, the rest – and the holds so far.
private struct RoutineBreathingPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        let options = step.breathing
        let rounds = max(1, options.rounds)
        let round = model.currentBlock?.round ?? 1
        VStack(spacing: 14) {
            Text(verbatim: tr("Round \(round)/\(rounds)", "Runde \(round)/\(rounds)"))
                .eyebrowStyle()
                .opacity(0.85)
            switch model.currentBlock {
            case .breaths?:
                WimHofBreathsView(model: model, breaths: max(1, options.breaths), round: round)
            case .retention?:
                VStack(spacing: 10) {
                    Text(verbatim: tr("Breathe out – and hold", "Ausatmen – und halten"))
                        .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                        .opacity(0.9)
                    Text(verbatim: TimeCode.clock(model.blockElapsed))
                        .sessionTimer(64, weight: .light, maxScale: 1.15)
                        .contentTransition(.numericText())
                    BreatheButton { model.breatheNow() }
                }
            case .recovery?:
                WimHofRecoveryView(model: model, duration: model.blockDuration ?? 20)
            case .rest?:
                WimHofRestView(model: model, duration: model.blockDuration ?? WimHofPlan.restSeconds)
            case nil:
                EmptyView()
            }
            if !model.holds.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(model.holds.enumerated()), id: \.offset) { i, hold in
                        MetaPill(text: tr("R\(i + 1) \(TimeCode.clock(hold))", "R\(i + 1) \(TimeCode.clock(hold))"), symbol: "timer")
                    }
                }
            }
        }
    }
}

/// The big round "Breathe" button that ends the hold.
private struct BreatheButton: View {
    let action: () -> Void
    @ScaledMetric(relativeTo: .title) private var unit: CGFloat = 1

    var body: some View {
        let size = 190 * min(1.2, max(1, unit))
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: "wind")
                    .font(.system(size: 34, weight: .medium))
                Text(verbatim: tr("Breathe", "Atmen"))
                    .sessionDisplay(30, relativeTo: .title, maxScale: 1.2)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(Palette.ocean.middle)
        .keyboardShortcut(.defaultAction)
        .accessibilityHint(Text(verbatim: tr("Ends the hold", "Beendet das Luftanhalten")))
    }
}

/// The breaths of a round: the orb grows and falls with each breath – its own 30 fps timeline.
private struct WimHofBreathsView: View {
    let model: RoutineRunModel
    let breaths: Int
    let round: Int

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: model.isPaused)) { context in
            let breath = model.wimHofBreath(at: context.date)
            VStack(spacing: 14) {
                ZStack {
                    BreathOrb(scale: breath?.scale ?? 0.55, palette: .ocean, size: 270)
                    if let breath {
                        VStack(spacing: 0) {
                            Text(verbatim: "\(breath.number)")
                                .sessionTimer(68, weight: .semibold, maxScale: 1.15)
                                .contentTransition(.numericText())
                            Text(verbatim: "/\(breaths)")
                                .sessionTimer(20, relativeTo: .title3, weight: .medium)
                                .opacity(0.7)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: "\(breath.number) / \(breaths)"))
                    } else {
                        Text(verbatim: tr("Round \(round)", "Runde \(round)"))
                            .sessionDisplay(32, relativeTo: .title)
                    }
                }
                Text(verbatim: breath.map { $0.phase.title } ?? tr("Breathe in deeply, let go", "Tief ein, locker aus"))
                    .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                    .contentTransition(.opacity)
            }
        }
    }
}

/// The recovery breath: in for 2.5 s, hold, let go for 2.5 s.
private struct WimHofRecoveryView: View {
    let model: RoutineRunModel
    let duration: TimeInterval

    var body: some View {
        let seconds = model.blockElapsed
        VStack(spacing: 14) {
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: model.isPaused)) { context in
                    BreathOrb(scale: Self.scale(elapsed: model.blockSeconds(at: context.date), duration: duration), palette: .ocean, size: 250)
                }
                Text(verbatim: "\(Int(max(0, duration - seconds).rounded(.up)))")
                    .sessionTimer(56, weight: .light, maxScale: 1.15)
                    .contentTransition(.numericText(countsDown: true))
            }
            Text(verbatim: seconds < duration - WimHofPlan.recoveryBreath
                 ? tr("Breathe in deeply – and hold", "Tief einatmen – und halten")
                 : tr("Let go", "Loslassen"))
                .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                .contentTransition(.opacity)
        }
    }

    static func scale(elapsed: TimeInterval, duration: TimeInterval) -> Double {
        let breath = WimHofPlan.recoveryBreath
        if elapsed < breath { return 0.55 + 0.45 * elapsed / breath }
        if elapsed > duration - breath { return 1 - 0.45 * min(1, (elapsed - (duration - breath)) / breath) }
        return 1
    }
}

/// The rest between rounds: a slow swell, still with Reduce Motion.
private struct WimHofRestView: View {
    let model: RoutineRunModel
    let duration: TimeInterval
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: model.isPaused || reduceMotion)) { context in
                    let t = model.blockSeconds(at: context.date)
                    BreathOrb(scale: reduceMotion ? 0.8 : 0.75 + 0.1 * sin(t * 2 * .pi / 5), palette: .ocean, size: 250)
                }
                Text(verbatim: "\(Int(max(0, duration - model.blockElapsed).rounded(.up)))")
                    .sessionTimer(56, weight: .light, maxScale: 1.15)
            }
            Text(verbatim: tr("Breathe normally", "Ganz normal atmen"))
                .sessionDisplay(24, relativeTo: .title2, weight: .regular)
        }
    }
}

/// A prayer: posture, title and text of the current part – or the bell and your turn.
private struct RoutinePrayerPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep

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
                        .glassEffect(model.postureChanged ? .regular.tint(Palette.dusk.bottom.opacity(0.5)) : .clear, in: .capsule)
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
                            .opacity(0.9)
                    } else {
                        PrayerByHeart(model: model, part: part)
                    }
                case .sounds:
                    PrayerByHeart(model: model, part: part)
                }
            }
            .id(part.id)
            .transition(.opacity)
        }
    }

    /// A dot per part – a long prayer (more dots than fit across a phone) gets a bar and "5 / 40" instead.
    @ViewBuilder
    private func partProgress(count: Int) -> some View {
        if count <= 24 {
            HStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(.white.opacity(i < model.partIndex ? 0.9 : (i == model.partIndex ? 0.75 : 0.2)))
                        .frame(width: i == model.partIndex ? 22 : 7, height: 7)
                }
            }
        } else {
            VStack(spacing: 6) {
                ProgressView(value: Double(min(count, model.partIndex + 1)), total: Double(count))
                    .tint(.white)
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

/// A part you know by heart (or sounds only): the bell rang, now it's your turn – with its time.
private struct PrayerByHeart: View {
    let model: RoutineRunModel
    let part: PrayerPart

    var body: some View {
        let elapsed = model.partElapsed
        let left = max(0, part.seconds - elapsed)
        VStack(spacing: 12) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(1, elapsed / max(1, part.seconds)))
                    .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: elapsed)
                Image(systemName: "bell")
                    .font(.system(size: 40, weight: .light))
            }
            .frame(width: 150, height: 150)
            .accessibilityHidden(true)
            Text(verbatim: part.spoken ? tr("Your turn", "Jetzt du") : tr("By heart – your turn", "Auswendig – jetzt du"))
                .sessionDisplay(22, relativeTo: .title3, weight: .regular)
            Text(verbatim: TimeCode.clock(left.rounded(.up)))
                .sessionTimer(20, relativeTo: .title3, weight: .medium)
                .opacity(0.7)
        }
    }
}

/// Incantations: the recording or affirmation playing now, and your turn in the gap.
private struct RoutineAudioPanel: View {
    let model: RoutineRunModel
    let step: RoutineStep

    var body: some View {
        let a = step.affirmations
        let isGap: Bool = {
            if case .gap = model.audioStage { return true }
            return false
        }()
        VStack(spacing: 18) {
            Image(systemName: "waveform")
                .font(.system(size: 44, weight: .light))
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !model.isPaused && !isGap)
                .frame(width: 100, height: 100)
                .glassEffect(.clear, in: .circle)
                .accessibilityHidden(true)
            Text(verbatim: model.audioLine)
                .sessionDisplay(30, relativeTo: .title, weight: .regular, italic: true)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .minimumScaleFactor(0.6)
                .id(model.audioLine)
                .transition(.opacity.combined(with: .offset(y: 8)))
                .animation(.easeInOut(duration: 0.6), value: model.audioLine)
            if isGap {
                Text(verbatim: tr("Now you – say it out loud.", "Jetzt du – sag es laut."))
                    .font(.system(.subheadline, design: .serif))
                    .opacity(0.8)
            }
            let detailText = detail(a)
            if !detailText.isEmpty {
                Text(verbatim: detailText).eyebrowStyle().opacity(0.7)
            }
            if step.music.isOn, model.audioLine != step.music.displayTitle {
                Label { Text(verbatim: step.music.displayTitle).lineLimit(1) } icon: { Image(systemName: "music.note") }
                    .font(.caption)
                    .opacity(0.65)
            }
        }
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
}
