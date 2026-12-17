import SwiftUI
import SwiftData
import MariaCore

/// The morning routine, full screen: steps at the top, the current step big in the middle, the next action at the
/// bottom – then the summary.
struct RoutineView: View {
    @Bindable var model: RoutineRunModel
    @Environment(AppModel.self) private var app
    @State private var showEndConfirm = false
    @State private var shownVoiceNote: String?

    private var palette: Palette {
        if model.phase == .finished { return .dawn }
        return model.currentStep?.effect.palette ?? .dawn
    }

    private var isChallenge: Bool {
        model.phase == .running && model.currentStep?.kind == .challenge
    }

    var body: some View {
        ZStack {
            backdrop
            if model.phase == .finished, let run = model.run {
                RoutineSummaryView(model: model, run: run)
                    .transition(.opacity)
            } else if model.isEmptyRoutine {
                emptyRoutine
            } else if let progress = model.voiceProgress {
                voicePreparation(progress)
                    .transition(.opacity)
            } else if let step = model.currentStep {
                VStack(spacing: 0) {
                    topBar
                    // A prayer on its own has one step – its parts show the progress.
                    if model.steps.count > 1 {
                        RoutineStepStrip(steps: model.steps, currentIndex: model.index,
                                         statuses: model.steps.indices.map { model.status(of: $0) },
                                         progress: model.stepProgress)
                            .padding(.top, 14)
                            .frame(maxWidth: 620)
                    }
                    Spacer(minLength: 10)
                    header(step)
                    Spacer(minLength: 10)
                    center(step)
                        .frame(maxWidth: 620)
                    Spacer(minLength: 10)
                    captionLine(step)
                    controls(step)
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.45), value: model.index)
        .animation(.easeInOut(duration: 0.6), value: model.phase)
        .confirmationDialog(Text(verbatim: model.routine.endQuestion), isPresented: $showEndConfirm, titleVisibility: .visible) {
            Button { model.finish(save: true) } label: { Text(verbatim: tr("End and save", "Beenden und speichern")) }
            Button(role: .destructive) { app.closeRoutine() } label: { Text(verbatim: tr("End without saving", "Beenden ohne Speichern")) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Keep going", "Weitermachen")) }
        } message: {
            Text(verbatim: endMessage)
        }
        .overlay(alignment: .top) {
            // A line that couldn't be made: said once, quietly, then gone.
            if let note = shownVoiceNote {
                Text(verbatim: note)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, 24)
                    .padding(.top, 64)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: model.voiceNote) { _, note in
            guard let note else { return }
            withAnimation(.snappy) { shownVoiceNote = note }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                withAnimation(.easeOut) { shownVoiceNote = nil }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: model.voiceProgress == nil)
        .background(keyboardShortcuts)
        .interactiveDismissDisabled()
        #if os(iOS)
        .persistentSystemOverlays(.hidden)
        #endif
    }

    private var endTitle: String { model.routine.endTitle }

    private var endMessage: String {
        let done = model.results.filter(\.isDone).count
        if done == 0 && model.totalElapsed < 30 {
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

    // MARK: Background

    @ViewBuilder
    private var backdrop: some View {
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

    // MARK: Top

    private var topBar: some View {
        HStack {
            Button { showEndConfirm = true } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text(verbatim: endTitle))
            Spacer()
            VStack(spacing: 2) {
                Text(verbatim: model.routine.displayTitle)
                    .eyebrowStyle()
                    .opacity(0.85)
                    .lineLimit(1)
                Text(verbatim: TimeCode.clock(model.totalElapsed))
                    .font(.timer(13, weight: .medium))
                    .opacity(0.7)
            }
            Spacer()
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
                Divider()
                Button(role: .destructive) { showEndConfirm = true } label: {
                    Label { Text(verbatim: endTitle) } icon: { Image(systemName: "stop.fill") }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text(verbatim: tr("Routine options", "Routine-Optionen")))
        }
    }

    // MARK: Header

    private func header(_ step: RoutineStep) -> some View {
        let showsNote = !step.note.isEmpty && (model.stepState != .running || step.kind == .check || step.isEmpty)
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
                Text(verbatim: step.displayTitle)
                    .font(.display(34))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
            if showsNote {
                Text(verbatim: step.note)
                    .font(.system(.body, design: .serif))
                    .italic()
                    .multilineTextAlignment(.center)
                    .opacity(0.82)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .id(step.id)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
    }

    // MARK: Center

    @ViewBuilder
    private func center(_ step: RoutineStep) -> some View {
        ZStack {
            switch model.stepState {
            case .ready:
                readyPanel(step)
            case .countdown(let n):
                VStack(spacing: 6) {
                    Text(verbatim: tr("Get ready", "Bereit machen"))
                        .font(.display(24, weight: .regular))
                        .opacity(0.8)
                    Text(verbatim: "\(n)")
                        .font(.display(130, weight: .light))
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: n)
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
    private func readyPanel(_ step: RoutineStep) -> some View {
        switch step.kind {
        case .timer:
            let choices = Array(Set(step.quickSeconds + [step.seconds])).filter { $0 > 0 }.sorted()
            VStack(spacing: 18) {
                Text(verbatim: TimeCode.clock(Double(model.chosenTarget)))
                    .font(.timer(88, weight: .thin))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: model.chosenTarget)
                if choices.count > 1 {
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            ForEach(choices, id: \.self) { seconds in
                                FilterChip(title: TimeCode.short(Double(seconds)), symbol: nil, isOn: model.chosenTarget == seconds,
                                           tint: step.effect.palette.middle) {
                                    model.selectTarget(seconds)
                                }
                            }
                        }
                    }
                }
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
                    .font(.timer(88, weight: .thin))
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
                            .font(.timer(34, weight: .semibold))
                    }
                Text(verbatim: tr("\(o.rounds) rounds · \(o.breaths) breaths · \(WimHofOptions.paceTitle(o.secondsPerBreath))",
                                  "\(o.rounds) Runden · \(o.breaths) Atemzüge · \(WimHofOptions.paceTitle(o.secondsPerBreath))"))
                    .font(.subheadline.weight(.medium))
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
                Text(verbatim: step.prayer.mode.title)
                    .font(.display(26))
                Text(verbatim: tr("\(step.prayer.parts.count) parts · about \(TimeCode.minutes(step.prayer.totalSeconds))",
                                  "\(step.prayer.parts.count) Teile · ca. \(TimeCode.minutes(step.prayer.totalSeconds))"))
                    .font(.subheadline)
                    .opacity(0.8)
                if let first = step.prayer.parts.first, !first.posture.isEmpty {
                    MetaPill(text: first.posture, symbol: "figure.stand")
                }
            }
        case .audio:
            let a = step.affirmations
            VStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .light))
                    .frame(width: 96, height: 96)
                    .glassEffect(.clear, in: .circle)
                Text(verbatim: audioSummary(a))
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

    private func audioSummary(_ a: AffirmationOptions) -> String {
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

    @ViewBuilder
    private func runningPanel(_ step: RoutineStep) -> some View {
        if step.isEmpty {
            VStack(spacing: 16) {
                RoutinePulse(symbol: step.symbol, tint: step.effect.palette.middle, size: 160, animated: !model.isPaused)
                Text(verbatim: step.kind == .prayer
                     ? tr("No prayer text yet.", "Noch kein Gebetstext.")
                     : tr("No recordings or affirmations yet.", "Noch keine Aufnahmen oder Affirmationen."))
                    .font(.system(.title3, design: .serif))
                Label { Text(verbatim: tr("Add it in the editor", "Im Editor hinzufügen")) } icon: { Image(systemName: "slider.horizontal.3") }
                    .font(.subheadline)
                    .opacity(0.75)
            }
        } else {
            switch step.kind {
            case .check:
                VStack(spacing: 14) {
                    RoutinePulse(symbol: step.symbol, tint: step.effect.palette.middle, animated: !model.isPaused)
                    Text(verbatim: TimeCode.clock(model.stepElapsed))
                        .font(.timer(44, weight: .light))
                        .contentTransition(.numericText())
                    Text(verbatim: tr("Maria keeps the time – tap Done when you’re finished.", "Maria misst die Zeit – tipp auf Erledigt, wenn du fertig bist."))
                        .font(.system(.subheadline, design: .serif))
                        .multilineTextAlignment(.center)
                        .opacity(0.75)
                }
            case .timer:
                RoutineTimerRing(elapsed: model.stepElapsed, target: Double(model.target), tint: step.effect.palette.bottom)
            case .challenge:
                challengePanel(step)
            case .breathing:
                breathingPanel(step)
            case .prayer:
                prayerPanel(step)
            case .audio:
                audioPanel(step)
            }
        }
    }

    // MARK: Plank

    private func challengePanel(_ step: RoutineStep) -> some View {
        let target = Double(model.target)
        let stage = ChallengeStage.at(model.stepElapsed, target: target)
        let best = step.effect == .plank ? model.records.plank : 0
        return VStack(spacing: 14) {
            Text(verbatim: stage.headline)
                .font(.display(stage.isOvertime ? 34 : 28))
                .shadow(color: stage.isOvertime ? .orange.opacity(0.8) : .clear, radius: 12)
                .id(stage.headline)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .animation(.spring(duration: 0.5), value: stage.headline)
            ZStack {
                ChallengeDial(elapsed: model.stepElapsed, target: target, size: 270)
                VStack(spacing: 4) {
                    if stage.isOvertime {
                        Text(verbatim: TimeCode.clock(model.stepElapsed))
                            .font(.timer(66, weight: .semibold))
                            .contentTransition(.numericText())
                        Text(verbatim: "+" + TimeCode.clock(model.stepElapsed - target))
                            .font(.timer(22, weight: .semibold))
                            .foregroundStyle(Color(hue: 0.12, saturation: 0.75, brightness: 1))
                    } else {
                        Text(verbatim: TimeCode.clock((target - model.stepElapsed).rounded(.up)))
                            .font(.timer(70, weight: .thin))
                            .contentTransition(.numericText(countsDown: true))
                        Text(verbatim: tr("of \(TimeCode.clock(target))", "von \(TimeCode.clock(target))"))
                            .font(.subheadline)
                            .opacity(0.7)
                    }
                }
            }
            if best > 0 {
                let isRecord = model.stepElapsed > best
                MetaPill(text: isRecord ? tr("New record!", "Neuer Rekord!") : tr("Best \(TimeCode.clock(best))", "Rekord \(TimeCode.clock(best))"),
                         symbol: isRecord ? "trophy.fill" : "trophy")
                    .animation(.snappy, value: isRecord)
            }
        }
    }

    // MARK: Wim Hof

    @ViewBuilder
    private func breathingPanel(_ step: RoutineStep) -> some View {
        let options = step.breathing
        let rounds = max(1, options.rounds)
        let round = model.currentBlock?.round ?? 1
        VStack(spacing: 14) {
            Text(verbatim: tr("Round \(round)/\(rounds)", "Runde \(round)/\(rounds)"))
                .eyebrowStyle()
                .opacity(0.85)
            switch model.currentBlock {
            case .breaths?:
                ZStack {
                    BreathOrb(scale: model.breath?.scale ?? 0.55, palette: .ocean, size: 270)
                    if let breath = model.breath {
                        VStack(spacing: 0) {
                            Text(verbatim: "\(breath.number)")
                                .font(.timer(68, weight: .semibold))
                                .contentTransition(.numericText())
                                .animation(.snappy, value: breath.number)
                            Text(verbatim: "/\(max(1, options.breaths))")
                                .font(.timer(20, weight: .medium))
                                .opacity(0.7)
                        }
                    } else {
                        Text(verbatim: tr("Round \(round)", "Runde \(round)"))
                            .font(.display(32))
                    }
                }
                Text(verbatim: model.breath.map { $0.phase.title } ?? tr("Breathe in deeply, let go", "Tief ein, locker aus"))
                    .font(.display(24, weight: .regular))
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: model.breath?.phase)
            case .retention?:
                VStack(spacing: 10) {
                    Text(verbatim: tr("Breathe out – and hold", "Ausatmen – und halten"))
                        .font(.display(24, weight: .regular))
                        .opacity(0.9)
                    Text(verbatim: TimeCode.clock(model.blockElapsed))
                        .font(.timer(64, weight: .light))
                        .contentTransition(.numericText())
                    Button { model.breatheNow() } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "wind")
                                .font(.system(size: 34, weight: .medium))
                            Text(verbatim: tr("Breathe", "Atmen"))
                                .font(.display(30))
                        }
                        .frame(width: 190, height: 190)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .tint(Palette.ocean.middle)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityHint(Text(verbatim: tr("Ends the hold", "Beendet das Luftanhalten")))
                }
            case .recovery?:
                let duration = model.blockDuration ?? 20
                ZStack {
                    BreathOrb(scale: recoveryScale(elapsed: model.blockElapsed, duration: duration), palette: .ocean, size: 250)
                    Text(verbatim: "\(Int(max(0, duration - model.blockElapsed).rounded(.up)))")
                        .font(.timer(56, weight: .light))
                        .contentTransition(.numericText(countsDown: true))
                }
                Text(verbatim: model.blockElapsed < duration - WimHofPlan.recoveryBreath
                     ? tr("Breathe in deeply – and hold", "Tief einatmen – und halten")
                     : tr("Let go", "Loslassen"))
                    .font(.display(24, weight: .regular))
                    .contentTransition(.opacity)
            case .rest?:
                let duration = model.blockDuration ?? WimHofPlan.restSeconds
                ZStack {
                    BreathOrb(scale: 0.75 + 0.1 * sin(model.blockElapsed * 2 * .pi / 5), palette: .ocean, size: 250)
                    Text(verbatim: "\(Int(max(0, duration - model.blockElapsed).rounded(.up)))")
                        .font(.timer(56, weight: .light))
                }
                Text(verbatim: tr("Breathe normally", "Ganz normal atmen"))
                    .font(.display(24, weight: .regular))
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

    /// Recovery breath: in for 2.5 s, hold, let go for 2.5 s.
    private func recoveryScale(elapsed: TimeInterval, duration: TimeInterval) -> Double {
        let breath = WimHofPlan.recoveryBreath
        if elapsed < breath { return 0.55 + 0.45 * elapsed / breath }
        if elapsed > duration - breath { return 1 - 0.45 * min(1, (elapsed - (duration - breath)) / breath) }
        return 1
    }

    // MARK: Prayer

    @ViewBuilder
    private func prayerPanel(_ step: RoutineStep) -> some View {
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
                        .font(.display(26))
                        .multilineTextAlignment(.center)
                }
                if part.repeats > 1 {
                    MetaPill(text: tr("Say it \(part.repeats)×", "\(part.repeats)× sprechen"), symbol: "repeat")
                }
                switch step.prayer.mode {
                case .text:
                    prayerText(part.text)
                case .audio:
                    if part.spoken && !part.text.isEmpty {
                        prayerText(part.text)
                            .opacity(0.9)
                    } else {
                        byHeart(part)
                    }
                case .sounds:
                    byHeart(part)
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

    private func prayerText(_ text: String) -> some View {
        ScrollView {
            Text(verbatim: text)
                .font(.display(24, weight: .regular))
                .lineSpacing(7)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 340)
    }

    /// A part you know by heart (or sounds only): the bell rang, now it's your turn – with its time.
    private func byHeart(_ part: PrayerPart) -> some View {
        let left = max(0, part.seconds - model.partElapsed)
        return VStack(spacing: 12) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(1, model.partElapsed / max(1, part.seconds)))
                    .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "bell")
                    .font(.system(size: 40, weight: .light))
            }
            .frame(width: 150, height: 150)
            Text(verbatim: part.spoken ? tr("Your turn", "Jetzt du") : tr("By heart – your turn", "Auswendig – jetzt du"))
                .font(.display(22, weight: .regular))
            Text(verbatim: TimeCode.clock(left.rounded(.up)))
                .font(.timer(20, weight: .medium))
                .opacity(0.7)
        }
    }

    // MARK: Audio

    private func audioPanel(_ step: RoutineStep) -> some View {
        let a = step.affirmations
        let detail: String
        switch model.audioStage {
        case .file(let i):
            let count = max(1, model.audioFileCount)
            detail = tr("Recording \(i + 1) of \(count)", "Aufnahme \(i + 1) von \(count)")
        case .line(let i, let round), .gap(let i, let round, _):
            let rounds = max(1, a.repeats)
            let base = tr("Affirmation \(i + 1) of \(a.lines.count)", "Affirmation \(i + 1) von \(a.lines.count)")
            detail = rounds > 1 ? base + " · " + tr("round \(round + 1)/\(rounds)", "Durchgang \(round + 1)/\(rounds)") : base
        case .idle:
            detail = step.music.source == .library ? tr("Music app · until you tap done", "Musik-App · bis du auf Fertig tippst") : ""
        case .finished:
            detail = ""
        }
        let isGap: Bool
        if case .gap = model.audioStage { isGap = true } else { isGap = false }
        return VStack(spacing: 18) {
            Image(systemName: "waveform")
                .font(.system(size: 44, weight: .light))
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !model.isPaused && !isGap)
                .frame(width: 100, height: 100)
                .glassEffect(.clear, in: .circle)
            Text(verbatim: model.audioLine)
                .font(.display(30, weight: .regular))
                .italic()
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
            if !detail.isEmpty {
                Text(verbatim: detail).eyebrowStyle().opacity(0.7)
            }
            if step.music.isOn, model.audioLine != step.music.displayTitle {
                Label { Text(verbatim: step.music.displayTitle).lineLimit(1) } icon: { Image(systemName: "music.note") }
                    .font(.caption)
                    .opacity(0.65)
            }
        }
    }

    // MARK: Bottom

    @ViewBuilder
    private func captionLine(_ step: RoutineStep) -> some View {
        let shows = (step.kind == .timer || step.kind == .challenge) && model.stepState == .running && !model.caption.isEmpty
        Text(verbatim: shows ? model.caption : " ")
            .font(.system(.title3, design: .serif))
            .italic()
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .opacity(shows ? 0.9 : 0)
            .id(model.caption)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.5), value: model.caption)
            .padding(.bottom, 14)
    }

    private func controls(_ step: RoutineStep) -> some View {
        let action = model.primaryAction
        // Holding the breath: the big "Breathe" button sits in the middle.
        let showsPrimary = action != .none && action != .breathe
        let tint = isChallenge ? ChallengeStage.at(model.stepElapsed, target: Double(model.target)).primary.color : palette.middle
        return VStack(spacing: 14) {
            GlassEffectContainer(spacing: 24) {
                HStack(spacing: 22) {
                    Button { model.skip() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.title3)
                            .frame(width: 56, height: 56)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(Text(verbatim: tr("Skip step", "Schritt überspringen")))
                    Button { model.primary() } label: {
                        Label { Text(verbatim: action.title) } icon: { Image(systemName: action.symbol) }
                            .font(.title3.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .frame(minWidth: 150)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(tint)
                    .opacity(showsPrimary ? 1 : 0)
                    .allowsHitTesting(showsPrimary)
                    .accessibilityHidden(!showsPrimary)
                    .keyboardShortcut(showsPrimary ? KeyboardShortcut.defaultAction : nil)
                    Button { model.togglePause() } label: {
                        Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                            .font(.title3)
                            .frame(width: 56, height: 56)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(Text(verbatim: model.isPaused ? tr("Resume", "Fortsetzen") : tr("Pause", "Pause")))
                }
            }
            Button { showEndConfirm = true } label: {
                Label { Text(verbatim: endTitle) } icon: { Image(systemName: "stop.fill") }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
        }
    }

    // MARK: Voice before the start

    /// The voice is being made for lines it hasn't spoken yet – a prayer read for the first time, a line you edited.
    private func voicePreparation(_ progress: Double) -> some View {
        let choice = VoiceChoice(rawValue: app.voice.setup.defaultChoice.rawValue) ?? .primary
        return VStack(spacing: 0) {
            HStack {
                // Nothing has started yet: X just closes.
                Button { app.closeRoutine() } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text(verbatim: tr("Close", "Schließen")))
                Spacer()
            }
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
                VStack(spacing: 6) {
                    Text(verbatim: model.routine.displayTitle)
                        .eyebrowStyle()
                        .opacity(0.8)
                    Text(verbatim: tr("Preparing \(app.voice.displayName(for: choice))", "\(app.voice.displayName(for: choice)) wird vorbereitet"))
                        .font(.display(26, weight: .regular))
                        .multilineTextAlignment(.center)
                    Text(verbatim: tr("Only the first time – then it speaks offline and on your watch too.",
                                      "Nur beim ersten Mal – danach spricht die Stimme auch offline und auf der Watch."))
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .opacity(0.75)
                }
                Button { model.startWithoutWaiting() } label: {
                    Label { Text(verbatim: tr("Start now", "Jetzt starten")) } icon: { Image(systemName: "play.fill") }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                Text(verbatim: tr("Lines that aren’t ready yet use the Apple voice.", "Noch nicht fertige Sätze spricht die Apple-Stimme."))
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .opacity(0.6)
            }
            .frame(maxWidth: 420)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: Empty routine

    private var emptyRoutine: some View {
        VStack(spacing: 18) {
            Image(systemName: "sunrise")
                .font(.system(size: 54, weight: .light))
            Text(verbatim: tr("No steps switched on", "Keine Schritte eingeschaltet"))
                .font(.display(30))
            Text(verbatim: tr("Switch steps on in the editor – then your morning can start.", "Schalte im Editor Schritte ein – dann kann dein Morgen starten."))
                .font(.system(.body, design: .serif))
                .multilineTextAlignment(.center)
                .opacity(0.8)
            HStack(spacing: 12) {
                Button {
                    app.closeRoutine()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { app.sheet = .routineEditor }
                } label: {
                    Label { Text(verbatim: tr("Edit", "Bearbeiten")) } icon: { Image(systemName: "slider.horizontal.3") }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.dawn.middle)
                Button { app.closeRoutine() } label: {
                    Text(verbatim: tr("Close", "Schließen")).padding(.horizontal, 10).padding(.vertical, 6)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(30)
    }

    // MARK: Keys

    /// Space pauses, → skips, ← goes back a step, Esc asks to end (Mac and iPad keyboards). Only while the routine
    /// runs – on the summary, space and arrows belong to the note field.
    private var keyboardShortcuts: some View {
        ZStack {
            if model.phase == .running {
                Button("") { model.togglePause() }.keyboardShortcut(.space, modifiers: [])
                Button("") { model.skip() }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { model.previousStep() }.keyboardShortcut(.leftArrow, modifiers: [])
            }
            Button("") {
                if model.phase == .finished || model.voiceProgress != nil { app.closeRoutine() } else { showEndConfirm = true }
            }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}
