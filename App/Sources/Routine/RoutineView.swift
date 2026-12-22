import SwiftUI
import SwiftData
import MariaCore

/// The morning routine, a prayer or an incantation, full screen – in the same grammar as the player: minimize · title ·
/// options on top, the steps, the clock of the current step as big as the screen allows in the middle, one primary
/// control with Back and Pause, and Skip · Steps · End underneath. All motion lives in the glow along the screen's
/// edge, in the step's colours. Starting is instant (the first step begins on its own); the chevron leaves the
/// routine running in the mini player.
///
/// Every step clearly begins (ready, its name big, Start), clearly ends ("Done!" with its result for a moment) and
/// stays reachable: Back, "Undo" right after going on, and a tap on a finished step in the strip or the overview.
///
/// Performance: the screen itself reads only what changes rarely (step, state, caption). Clocks, the strip and the
/// glow are leaf views that redraw once a second or inside their own TimelineView.
struct RoutineView: View {
    @Bindable var model: RoutineRunModel
    @Environment(AppModel.self) private var app
    @State private var showEndConfirm = false
    /// Read on the tap: no step done and under 30 seconds – nothing could be saved, so the dialog only offers to end.
    @State private var endIsShort = false
    @State private var shownVoiceNote: String?
    @State private var leftOutNoteShown = false

    private var palette: VividPalette { RoutineSky.palette(of: model) }

    var body: some View {
        ZStack {
            RoutineSky(model: model)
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
        .animation(.snappy, value: model.undoOffer?.id)
        .confirmationDialog(Text(verbatim: model.routine.endQuestion), isPresented: $showEndConfirm, titleVisibility: .visible) {
            if endIsShort {
                Button(role: .destructive) { app.closeRoutine() } label: { Text(verbatim: tr("End", "Beenden")) }
            } else {
                Button { model.finish(save: true) } label: { Text(verbatim: tr("End and save", "Beenden und speichern")) }
                Button(role: .destructive) { app.closeRoutine() } label: { Text(verbatim: tr("End without saving", "Beenden ohne Speichern")) }
            }
            Button(role: .cancel) {} label: { Text(verbatim: backTitle) }
        } message: {
            Text(verbatim: endMessage)
        }
        .sheet(isPresented: $model.isOverviewShown) {
            RoutineOverviewSheet(model: model)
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

    /// The neutral way back in the end dialog.
    private var backTitle: String {
        if model.routine.isPrayer { return tr("Back to the prayer", "Zurück zum Gebet") }
        if model.routine.isIncantation { return tr("Back to the incantation", "Zurück zur Incantation") }
        return tr("Back to the routine", "Zurück zur Routine")
    }

    /// Ending early always asks first – the owner's rule: X never ends a routine without a second question. With no
    /// step done and under 30 seconds nothing could be saved, so the dialog only offers to end. Read on the tap.
    private func requestEnd() {
        let done = model.results.filter(\.isDone).count
        endIsShort = done == 0 && model.activeSecondsNow < 30
        showEndConfirm = true
    }

    /// Read when the dialog opens – not tied to the once-a-second clock, so the screen doesn't redraw with it. No
    /// streak talk; during breathing it adds what to do when dizzy.
    private var endMessage: String {
        let done = model.results.filter(\.isDone).count
        let saved: String
        if endIsShort {
            saved = tr("Under 30 seconds nothing is saved.", "Unter 30 Sekunden wird nichts gespeichert.")
        } else if model.routine.isPrayer {
            saved = tr("If you save, the prayer appears in your journal.", "Wenn du speicherst, erscheint das Gebet in deinem Tagebuch.")
        } else if model.routine.isIncantation {
            saved = tr("If you save, it appears in your journal.", "Wenn du speicherst, erscheint sie in deinem Tagebuch.")
        } else {
            saved = tr("\(done) of \(model.steps.count) steps done. If you save, the morning appears in your journal.",
                       "\(done) von \(model.steps.count) Schritten erledigt. Wenn du speicherst, erscheint der Morgen in deinem Tagebuch.")
        }
        guard model.currentStep?.kind == .breathing else { return saved }
        return saved + " " + tr("If you feel dizzy, stop and breathe normally.", "Wenn dir schwindelig ist: aufhören und normal atmen.")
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
                    .padding(.top, 10)
                    .frame(maxWidth: 620)
            }
            RoutineStage(model: model, step: step)
                .frame(maxWidth: 760, maxHeight: .infinity)
                .padding(.top, 14)
                .padding(.bottom, 6)
            captionLine(step)
            RoutineControls(model: model) { requestEnd() }
        }
        .padding(.horizontal, 18)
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
            // Tapped "Done" or skipped by mistake: back.
            Button { model.previousStep() } label: {
                Label { Text(verbatim: tr("Back", "Zurück")) } icon: { Image(systemName: "backward.end.fill") }
            }
            .disabled(!model.canGoBack)
            if model.stepState == .running {
                Button { model.restartStep() } label: {
                    Label { Text(verbatim: tr("Start this step over", "Diesen Schritt neu starten")) } icon: { Image(systemName: "arrow.counterclockwise") }
                }
            }
            if model.steps.count > 1 {
                Button { model.isOverviewShown = true } label: {
                    Label { Text(verbatim: tr("Steps and order", "Schritte und Reihenfolge")) } icon: { Image(systemName: "list.bullet") }
                }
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
            Button(role: .destructive) { requestEnd() } label: {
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
        let undo = model.undoOffer
        if showsVoiceNote || showsLeftOut || undo != nil {
            VStack(spacing: 8) {
                // Went on with a tap: a few seconds to take it back.
                if let undo {
                    SessionNote(text: undo.text, symbol: "arrow.uturn.backward",
                                actionTitle: tr("Undo", "Rückgängig"), action: { model.undo() })
                        .id(undo.id)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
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

    // MARK: Caption

    @ViewBuilder
    private func captionLine(_ step: RoutineStep) -> some View {
        let shows = (step.kind == .timer || step.kind == .challenge) && model.stepState == .running && !model.caption.isEmpty
        Text(verbatim: shows ? model.caption : " ")
            .font(.title3)
            .italic()
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .opacity(shows ? 0.9 : 0)
            .id(model.caption)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.5), value: model.caption)
            .padding(.bottom, 12)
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
                // Still in the middle – the edge glow moves, the bar shows the progress.
                Image(systemName: "waveform")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(palette.ribbon)
                    .accessibilityHidden(true)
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
                ProgressView(value: max(0, min(1, progress)))
                    .tint(palette.accent)
                    .frame(maxWidth: 260)
                    .animation(.easeInOut, value: progress)
                    .accessibilityLabel(Text(verbatim: preparing))
                    .accessibilityValue(Text(verbatim: "\(Int(progress * 100)) %"))
            }
            .frame(maxWidth: 420)
            Spacer()
            VStack(spacing: 10) {
                SessionPrimaryButton(title: tr("Start now", "Jetzt starten"), symbol: "play.fill", tint: palette.accent) {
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
                    .font(.body)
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

    /// Space pauses, → skips, ← goes back, ⌘Z undoes going on, Return is the big button, Esc minimizes (Mac and iPad
    /// keyboards). Only while the routine runs – on the summary, space and arrows belong to the note field.
    private var keyboardShortcuts: some View {
        let action = model.primaryAction
        let isRunning = model.phase == .running && model.hasStarted && model.voiceProgress == nil && !model.isOverviewShown
        return ZStack {
            if isRunning {
                Button("") { model.togglePause() }.keyboardShortcut(.space, modifiers: [])
                Button("") { model.skip() }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { model.previousStep() }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("") {
                    if model.undoOffer != nil { model.undo() } else { model.previousStep() }
                }
                .keyboardShortcut("z", modifiers: .command)
                if action != .none {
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

/// The strip of steps with the current one filling up – a finished step is a tap away.
private struct RoutineStripLeaf: View {
    let model: RoutineRunModel

    var body: some View {
        RoutineStepStrip(steps: model.steps, currentIndex: model.index,
                         statuses: model.steps.indices.map { model.status(of: $0) },
                         progress: model.stepProgress,
                         canJump: { model.canJump(to: $0) },
                         onJump: { model.jump(to: $0) })
    }
}

/// Back · the big button · Pause – and Skip · Steps · End underneath.
private struct RoutineControls: View {
    let model: RoutineRunModel
    let onEnd: () -> Void

    var body: some View {
        let action = model.primaryAction
        let showsPrimary = action != .none
        let palette = model.currentStep?.vividPalette ?? .sunrise
        VStack(spacing: 12) {
            SessionControlGroup {
                SessionIconButton(symbol: "backward.end.fill", label: tr("Back", "Zurück"), diameter: 56, font: .title3) {
                    model.previousStep()
                }
                .disabled(!model.canGoBack)
                .opacity(model.canGoBack ? 1 : 0.45)
            } primary: {
                SessionPrimaryButton(title: action.title, symbol: action.symbol, tint: palette.accent) { model.primary() }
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
            HStack(spacing: 10) {
                if model.stepState != .done {
                    SessionCapsuleButton(title: model.isRevisit ? tr("Keep as it was", "Lassen wie es war") : tr("Skip", "Überspringen"),
                                         symbol: model.isRevisit ? "arrow.uturn.forward" : "forward.end.fill") {
                        model.skip()
                    }
                }
                if model.steps.count > 1 {
                    SessionCapsuleButton(title: tr("Steps", "Schritte"), symbol: "list.bullet") {
                        model.isOverviewShown = true
                    }
                }
                SessionEndButton(title: model.routine.endTitle, action: onEnd)
            }
        }
    }
}
