import SwiftUI
import SwiftData
import MariaCore

/// The session screen. Every start runs at once: a short arrival countdown (with an optional mood row) leads straight
/// into the session – nothing to confirm first. Layout follows the shared session grammar (`SessionComponents`):
/// minimize · title · options on top, the main element in the middle, one primary control with a glass group, End.
///
/// Performance: this view reads only what changes rarely (phase, part, line, chrome). The clock, the progress bar, the
/// breathing orb and eyes-closed mode are leaf views – they redraw once a second (or inside their own TimelineView)
/// without re-rendering the screen around them.
struct PlayerView: View {
    @Bindable var player: PlayerModel
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var showEndConfirm = false
    /// Read on the tap: under 30 seconds nothing could be saved, so the dialog only offers to end.
    @State private var endIsShort = false
    @State private var showSafetyNotes = false
    @State private var dragOffset: CGFloat = 0
    @State private var chromeVisible = true
    @AppStorage(Prefs.moodCheckIn) private var moodCheckIn = true

    /// Controls are always visible except while a session is playing undisturbed (and always with VoiceOver).
    private var chromeShown: Bool { chromeVisible || player.phase != .playing || voiceOver }

    var body: some View {
        let palette = player.spec.palette
        ZStack {
            PlayerBackdrop(player: player, palette: palette, dimmed: player.phase == .playing && !chromeVisible)

            if player.eyesClosed {
                EyesClosedView(player: player, palette: palette)
                    .transition(.opacity)
            } else if player.phase == .finished {
                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                    CompletionView(player: player)
                }
                .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    topBar
                        .opacity(chromeShown ? 1 : 0)
                        .allowsHitTesting(chromeShown)
                    Spacer(minLength: 12)
                    center(palette)
                    Spacer(minLength: 12)
                    bottom(palette)
                }
                .padding(.horizontal, 24)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .offset(y: max(0, dragOffset))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            guard player.isActive else { return }
            withAnimation { player.eyesClosed.toggle() }
            Haptics.play(.light)
        }
        .onTapGesture { player.registerInteraction() }
        // The summary scrolls: there the swipe gesture stays out of the way.
        .gesture(swipeGesture, including: player.phase == .finished ? .subviews : .all)
        .task(id: player.interactionCount) {
            withAnimation(.easeOut(duration: 0.35)) { chromeVisible = true }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled && player.phase == .playing {
                withAnimation(.easeInOut(duration: 1.4)) { chromeVisible = false }
            }
        }
        .onChange(of: player.phase) { _, phase in
            if phase != .playing { withAnimation { chromeVisible = true } }
            else { player.registerInteraction() }
        }
        .confirmationDialog("End this session?", isPresented: $showEndConfirm, titleVisibility: .visible) {
            if endIsShort {
                Button(role: .destructive) { app.closePlayer(discard: true) } label: {
                    Text(verbatim: tr("End session", "Sitzung beenden"))
                }
            } else {
                Button("End and save to journal") { player.finish(completed: false) }
                Button("End without saving", role: .destructive) { app.closePlayer(discard: true) }
            }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Back to the session", "Zurück zur Sitzung")) }
        } message: {
            Text(verbatim: endMessage)
        }
        .sheet(isPresented: $showSafetyNotes) {
            PlayerSafetyNotes(notes: player.safetyNotes)
        }
        .background(keyboardShortcuts)
        #if os(iOS)
        .statusBarHidden(player.eyesClosed || !chromeShown)
        .persistentSystemOverlays(player.eyesClosed || !chromeShown ? .hidden : .automatic)
        #endif
    }

    // MARK: Ending

    /// Ending early always asks first (a stray tap must never end a session). Under 30 seconds nothing could be
    /// saved, so the dialog only offers to end; later it offers to save or discard.
    private func requestEnd() {
        endIsShort = player.listenedTime < 30
        showEndConfirm = true
    }

    /// Read when the dialog opens. No streak talk; a breathing practice adds what to do when dizzy.
    private var endMessage: String {
        let saved = endIsShort
            ? tr("Under 30 seconds nothing is saved.", "Unter 30 Sekunden wird nichts gespeichert.")
            : tr("Saved sessions appear in your journal.", "Gespeicherte Sitzungen erscheinen in deinem Tagebuch.")
        guard player.isBreathingPractice else { return saved }
        return saved + " " + tr("If you feel dizzy, stop and breathe normally.", "Wenn dir schwindelig ist: aufhören und normal atmen.")
    }

    // MARK: Top bar

    private func leadingAction() {
        if player.isActive { app.minimizePlayer() } else { app.closePlayer() }
    }

    private var topBar: some View {
        SessionTopBar(
            leadingSymbol: player.isActive ? "chevron.down" : "xmark",
            leadingLabel: player.isActive ? String(localized: "Minimize") : String(localized: "Close"),
            leadingAction: { leadingAction() },
            center: {
                SessionTitle(eyebrow: player.contextTitle ?? "", title: player.isActive ? player.spec.title : "")
            },
            trailing: {
                if player.phase != .finished { optionsMenu }
            }
        )
    }

    private var optionsMenu: some View {
        Menu {
            Picker("Voice", selection: Binding(get: { player.voiceChoice }, set: { player.setVoice($0) })) {
                ForEach(VoiceChoice.allCases) { Text(app.voice.displayName(for: $0)).tag($0) }
            }
            Picker("Style", selection: Binding(get: { player.styleOverride }, set: { player.setStyle($0) })) {
                Text("Default (\(player.baseSpec.style.title))").tag(VoiceStyle?.none)
                ForEach(VoiceStyle.allCases) { Label($0.title, systemImage: $0.symbol).tag(VoiceStyle?.some($0)) }
            }
            Picker("Background", selection: Binding(get: { player.soundscape }, set: { player.setSoundscape($0) })) {
                ForEach(Soundscape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            Divider()
            Toggle(isOn: $player.captionsOn) { Label("Show spoken words", systemImage: "captions.bubble") }
            if player.isActive {
                Button { withAnimation { player.eyesClosed = true } } label: { Label("Eyes-closed mode", systemImage: "moon") }
                Divider()
                Button(role: .destructive) { requestEnd() } label: { Label("End session", systemImage: "stop.fill") }
            }
        } label: {
            SessionMenuLabel(symbol: "slider.horizontal.3")
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text("Session options"))
    }

    // MARK: Center

    @ViewBuilder
    private func center(_ palette: Palette) -> some View {
        switch player.phase {
        case .ready, .preparing, .countdown:
            arrival(palette)
        case .playing, .paused:
            activeCenter(palette)
        case .finished:
            EmptyView()
        }
    }

    /// The arrival moment: what is starting, the countdown (or the voice being prepared), and – if wanted – a mood
    /// row. Nothing here has to be answered: the session starts when the countdown ends.
    private func arrival(_ palette: Palette) -> some View {
        ViewThatFits(in: .vertical) {
            arrivalContent(compact: false)
            arrivalContent(compact: true)
        }
        .frame(maxWidth: 520)
    }

    private func arrivalContent(compact: Bool) -> some View {
        VStack(spacing: compact ? 14 : 22) {
            VStack(spacing: 8) {
                if !compact {
                    Text(player.spec.kind.title).eyebrowStyle().opacity(0.8)
                }
                Text(player.spec.title)
                    .sessionDisplay(compact ? 26 : 34, relativeTo: .largeTitle)
                    .multilineTextAlignment(.center)
                    .lineLimit(compact ? 1 : 3)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                if !compact {
                    Text(player.spec.subtitle.isEmpty ? TimeCode.short(player.duration) : player.spec.subtitle)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .opacity(0.8)
                }
            }
            switch player.phase {
            case .countdown(let n):
                SessionCountdownView(label: String(localized: "Settle in"), value: n) { player.skipCountdown() }
            case .preparing:
                preparing(compact: compact)
            default:
                EmptyView()
            }
            if moodCheckIn {
                VStack(spacing: 10) {
                    Text("How are you arriving?")
                        .font(.headline)
                    MoodPicker(mood: $player.moodBefore, compact: true)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 18)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            if !compact {
                arrivalChoices
            }
            if let note = player.prepareNote {
                Text(note)
                    .font(.caption)
                    .opacity(0.75)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func preparing(compact: Bool) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: 3)
                Circle().trim(from: 0, to: player.prepareProgress)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut, value: player.prepareProgress)
                Image(systemName: "waveform").font(.title)
                    .symbolEffect(.variableColor.iterative, options: .repeating)
            }
            .frame(width: compact ? 64 : 96, height: compact ? 64 : 96)
            .accessibilityElement()
            .accessibilityLabel(Text("Preparing \(app.voice.displayName(for: player.voiceChoice))’s voice"))
            .accessibilityValue(Text(verbatim: "\(Int(player.prepareProgress * 100)) %"))
            Text("Preparing \(app.voice.displayName(for: player.voiceChoice))’s voice")
                .sessionDisplay(22, relativeTo: .title2, weight: .regular)
                .multilineTextAlignment(.center)
                .accessibilityHidden(true)
            if !compact {
                Text("Only the first time – then it works offline.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .opacity(0.75)
            }
        }
    }

    /// Voice and soundscape for this session – optional, also in the options menu.
    private var arrivalChoices: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Menu {
                    Picker("Voice", selection: Binding(get: { player.voiceChoice }, set: { player.setVoice($0) })) {
                        ForEach(VoiceChoice.allCases) { Text(app.voice.displayName(for: $0)).tag($0) }
                    }
                } label: {
                    Label(app.voice.displayName(for: player.voiceChoice), systemImage: "waveform")
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                }
                .glassEffect(.clear.interactive(), in: .capsule)
                Menu {
                    Picker("Background", selection: Binding(get: { player.soundscape }, set: { player.setSoundscape($0) })) {
                        ForEach(Soundscape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                } label: {
                    Label(player.soundscape.title, systemImage: player.soundscape.symbol)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                }
                .glassEffect(.clear.interactive(), in: .capsule)
            }
        }
    }

    @ViewBuilder
    private func activeCenter(_ palette: Palette) -> some View {
        let segment = player.currentSegment
        let total = player.spec.segments.count
        VStack(spacing: 20) {
            if total > 1, let segment {
                Text("Part \(player.segmentIndex + 1) of \(total)  ·  \(segment.title.isEmpty ? segment.kind.title : segment.title)")
                    .eyebrowStyle()
                    .opacity(chromeShown ? 0.8 : 0.5)
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            if segment?.kind == .breathe {
                PlayerBreathOrb(player: player, palette: palette)
                    .onTapGesture { player.togglePlay() }
            } else if segment?.kind == .activity {
                VStack(spacing: 10) {
                    PlayerSegmentClock(player: player)
                        .sessionTimer(96, relativeTo: .largeTitle, weight: .thin, maxScale: 1.1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let caption = segment?.caption, !caption.isEmpty {
                        Text(caption)
                            .sessionDisplay(22, relativeTo: .title3, weight: .regular)
                            .multilineTextAlignment(.center)
                            .opacity(0.85)
                    }
                }
                .onTapGesture { player.togglePlay() }
            } else {
                VStack(spacing: 18) {
                    Text(segment?.title ?? "")
                        .sessionDisplay(34, relativeTo: .largeTitle)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.opacity)
                    if player.captionsOn && !player.currentLine.isEmpty {
                        Text(player.currentLine)
                            .sessionDisplay(21, relativeTo: .title3, weight: .regular, italic: true)
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                            .opacity(0.88)
                            .frame(maxWidth: 560)
                            .minimumScaleFactor(0.8)
                            .id(player.currentLine)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    } else if let caption = segment?.caption, !caption.isEmpty {
                        Text(caption)
                            .sessionDisplay(19, relativeTo: .body, weight: .regular)
                            .multilineTextAlignment(.center)
                            .opacity(0.75)
                            .frame(maxWidth: 520)
                    }
                    PlayerSegmentClock(player: player)
                        .sessionTimer(17, relativeTo: .subheadline, weight: .medium)
                        .opacity(0.6)
                }
                .animation(.easeInOut(duration: 0.8), value: player.currentLine)
                .onTapGesture { player.togglePlay() }
            }
            if player.phase == .paused {
                Label("Paused", systemImage: "pause.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassEffect(.clear, in: .capsule)
            }
        }
    }

    // MARK: Bottom

    @ViewBuilder
    private func bottom(_ palette: Palette) -> some View {
        switch player.phase {
        case .ready:
            VStack(spacing: 12) {
                safetyLine
                SessionPrimaryButton(title: tr("Start", "Starten"), symbol: "play.fill", tint: palette.middle) { player.begin() }
            }
        case .preparing:
            VStack(spacing: 10) {
                safetyLine
                SessionPrimaryButton(title: tr("Start now", "Jetzt starten"), symbol: "play.fill", tint: palette.middle) {
                    player.startWithoutWaiting()
                }
                Text(verbatim: tr("Lines that aren’t ready yet use the Apple voice.", "Noch nicht fertige Sätze spricht die Apple-Stimme."))
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .opacity(0.6)
            }
        case .countdown:
            VStack(spacing: 12) {
                safetyLine
                SessionPrimaryButton(title: tr("Start now", "Jetzt starten"), symbol: "play.fill", tint: palette.middle) {
                    player.skipCountdown()
                }
            }
        case .playing, .paused:
            activeControls(palette)
        case .finished:
            EmptyView()
        }
    }

    /// Before fast exhales or long holds (kapalabhati, Wim Hof-like breathing): one compact line above Start – no
    /// extra confirmation. Before Start, the practice's own safety notes are one tap away (not once the countdown
    /// runs: the session would start under them).
    @ViewBuilder
    private var safetyLine: some View {
        if player.needsSafetyLine {
            VStack(spacing: 8) {
                Label {
                    Text(verbatim: tr("Sit or lie down – never in water or while driving. If you feel dizzy or unwell, stop and breathe normally.",
                                      "Im Sitzen oder Liegen – nie im Wasser oder am Steuer. Wird dir schwindelig oder unwohl: aufhören und normal atmen."))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.shield")
                }
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.center)
                .opacity(0.9)
                if player.phase == .ready && !player.safetyNotes.isEmpty {
                    SessionCapsuleButton(title: tr("Read safety notes", "Sicherheitshinweise lesen"), symbol: "doc.text") {
                        showSafetyNotes = true
                    }
                }
            }
            .frame(maxWidth: 460)
        }
    }

    private func activeControls(_ palette: Palette) -> some View {
        VStack(spacing: 18) {
            PlayerProgress(player: player, palette: palette)
                .frame(maxWidth: 620)
                .opacity(chromeShown ? 1 : 0.35)
            SessionControlGroup {
                SessionIconButton(symbol: "backward.end.fill", label: String(localized: "Previous part"), diameter: 56, font: .title3) {
                    player.skipBack()
                }
            } primary: {
                PlayPauseButton(isPlaying: player.phase == .playing, tint: palette.middle) { player.togglePlay() }
            } trailing: {
                SessionIconButton(symbol: "forward.end.fill", label: String(localized: "Next part"), diameter: 56, font: .title3) {
                    player.skipForward()
                }
            }
            .opacity(chromeShown ? 1 : 0)
            .allowsHitTesting(chromeShown)
            // Ending early is always one tap away: under 30 seconds at once, later save to the journal or discard.
            SessionEndButton(title: String(localized: "End session")) { requestEnd() }
                .opacity(chromeShown ? 1 : 0)
                .allowsHitTesting(chromeShown)
        }
        .simultaneousGesture(LongPressGesture(minimumDuration: 1.2).onEnded { _ in requestEnd() })
    }

    // MARK: Gestures & keys

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onChanged { value in
                if abs(value.translation.height) > abs(value.translation.width) && value.translation.height > 0 {
                    dragOffset = value.translation.height * 0.6
                }
            }
            .onEnded { value in
                defer { withAnimation(.spring) { dragOffset = 0 } }
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx) {
                    if dy > 140 { leadingAction() }
                } else if player.isActive {
                    if dx < -60 { player.skipForward(); Haptics.play(.light) }
                    if dx > 60 { player.skipBack(); Haptics.play(.light) }
                }
            }
    }

    /// Return starts what is waiting (the countdown, a voice still preparing).
    private func primaryAction() {
        switch player.phase {
        case .ready: player.begin()
        case .preparing: player.startWithoutWaiting()
        case .countdown: player.skipCountdown()
        default: break
        }
    }

    /// Hidden buttons that provide keyboard shortcuts (space, arrows, return, escape) on Mac and iPad.
    /// Not on the completion screen: there space and arrows belong to the journal note.
    private var keyboardShortcuts: some View {
        ZStack {
            if player.phase != .finished {
                Button("") { player.togglePlay() }.keyboardShortcut(.space, modifiers: [])
                Button("") { player.skipForward() }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { player.skipBack() }.keyboardShortcut(.leftArrow, modifiers: [])
            }
            if !player.isActive && player.phase != .finished {
                Button("") { primaryAction() }.keyboardShortcut(.defaultAction)
            }
            Button("") { leadingAction() }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}

// MARK: - Leaf views

/// The practice's landscape with its shade. The drift stops while paused or with eyes closed.
private struct PlayerBackdrop: View {
    let player: PlayerModel
    let palette: Palette
    let dimmed: Bool

    var body: some View {
        let spec = player.spec
        ZStack {
            PracticeArt(seed: spec.id, palette: palette, motif: spec.artMotif, animated: true, showsOrb: false,
                        paused: player.phase != .playing || player.eyesClosed)
                .ignoresSafeArea()
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.42), location: 0),
                    .init(color: .black.opacity(0.08), location: 0.35),
                    .init(color: .black.opacity(0.12), location: 0.6),
                    .init(color: .black.opacity(0.55), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            Color.black
                .opacity(player.eyesClosed ? 0.95 : (player.phase == .finished ? 0.25 : (dimmed ? 0.22 : 0)))
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 1.4), value: player.eyesClosed)
                .animation(.easeInOut(duration: 1.4), value: dimmed)
        }
        .accessibilityHidden(true)
    }
}

/// The big round play/pause control – the primary control while a session runs.
private struct PlayPauseButton: View {
    let isPlaying: Bool
    let tint: Color
    let action: () -> Void
    @ScaledMetric(relativeTo: .title) private var unit: CGFloat = 1

    var body: some View {
        let size = 80 * min(1.25, max(1, unit))
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.title)
                .frame(width: size, height: size)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(tint)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
    }
}

/// The current part's remaining time – redraws once a second on its own.
private struct PlayerSegmentClock: View {
    let player: PlayerModel

    var body: some View {
        Text(verbatim: TimeCode.clock(player.segmentRemaining))
            .contentTransition(.numericText(countsDown: true))
    }
}

/// The parts bar with elapsed and remaining time. The bar glides between the once-a-second updates.
private struct PlayerProgress: View {
    let player: PlayerModel
    let palette: Palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            TimelineBar(segments: player.spec.segments, palette: palette, currentIndex: player.segmentIndex, progress: player.segmentProgress, height: 4) { index in
                player.jump(to: index)
            }
            .animation(player.phase == .playing && !reduceMotion ? .linear(duration: 1) : nil, value: player.elapsed)
            HStack {
                Text(verbatim: TimeCode.clock(player.elapsed))
                Spacer()
                Text(verbatim: "−" + TimeCode.clock(player.remaining))
            }
            .font(.timer(12, weight: .medium))
            .opacity(0.7)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(TimeCode.clock(player.elapsed)) / \(TimeCode.clock(player.duration))"))
        }
    }
}

/// The breathing orb: its own 30 fps timeline while playing, still while paused.
private struct PlayerBreathOrb: View {
    let player: PlayerModel
    let palette: Palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read so a jump while paused redraws the orb at its new place.
        let _ = player.second
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: player.phase != .playing)) { context in
            let state = player.breathState(at: context.date)
            let raw = state?.orbScale ?? 0.6
            // With Reduce Motion the orb still guides the breath, with a smaller swing.
            let scale = reduceMotion ? 0.72 + (raw - 0.72) * 0.4 : raw
            BreathOrb(scale: scale, palette: palette, size: 300)
                .overlay {
                    if let state {
                        VStack(spacing: 6) {
                            Text(state.phase.title)
                                .sessionDisplay(30, relativeTo: .title, maxScale: 1.3)
                            Text(verbatim: "\(Int(ceil(state.remaining)))")
                                .sessionTimer(22, relativeTo: .title2, weight: .regular)
                                .opacity(0.75)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
        }
    }
}

/// Eyes-closed mode: a dim, slow pulse (the breath if there is one) – a tap brings the controls back.
private struct EyesClosedView: View {
    let player: PlayerModel
    let palette: Palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let breathing = player.currentSegment?.kind == .breathe
        TimelineView(.animation(minimumInterval: 1.0 / 10.0, paused: player.phase != .playing || (reduceMotion && !breathing))) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let scale = player.breathState(at: context.date)?.orbScale ?? (reduceMotion ? 0.8 : 0.75 + 0.1 * sin(t * 2 * .pi / 8))
            VStack(spacing: 18) {
                Circle()
                    .fill(palette.bottom.opacity(0.35))
                    .frame(width: 70, height: 70)
                    .scaleEffect(scale)
                Text(player.currentSegment?.title ?? "")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.35))
                Text(verbatim: "−" + TimeCode.clock(player.remaining))
                    .font(.timer(12))
                    .foregroundStyle(.white.opacity(0.25))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation { player.registerInteraction() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Eyes-closed mode"))
        .accessibilityValue(Text(verbatim: player.currentSegment?.title ?? ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text(verbatim: tr("Shows the controls again", "Zeigt die Steuerung wieder")))
        .accessibilityAction { withAnimation { player.registerInteraction() } }
    }
}

// MARK: - Safety notes

/// The practice's safety notes, opened from the line above Start – to read, not to hear.
private struct PlayerSafetyNotes: View {
    let notes: [PracticeNote]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Gap.m) {
                    ForEach(notes) { note in
                        VStack(alignment: .leading, spacing: Gap.xs) {
                            Text(verbatim: note.title)
                                .font(.headline)
                                .foregroundStyle(Tone.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                            Text(verbatim: note.text)
                                .font(.body)
                                .foregroundStyle(Tone.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .surfaceCard()
                    }
                }
                .padding(Gap.page)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .pageBackground()
            .navigationTitle(Text(verbatim: tr("Safety notes", "Sicherheitshinweise")))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Done", "Fertig")) }
                }
            }
        }
        // Like the session underneath (and the routine's steps sheet): dark.
        .environment(\.colorScheme, .dark)
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }
}

// MARK: - Completion

/// After a session: the celebration and Done first, then streak, the confirmation (only once the journal entry is
/// really saved – with a small Maria and one nod), mood and note below. A failed save says so and offers to try again;
/// what was typed stays.
struct CompletionView: View {
    @Bindable var player: PlayerModel
    @Environment(AppModel.self) private var app
    @AppStorage(Prefs.moodCheckIn) private var moodCheckIn = true
    @AppStorage(BuddyPresence.storageKey) private var storedPresence = BuddyPresence.compact.rawValue
    @FocusState private var noteFocused: Bool
    /// The saved entry the nod belongs to – set after the note appears, so the nod plays once per saved session.
    @State private var nodFor: UUID?
    @State private var failedRetries = 0

    private var showsFigure: Bool { (BuddyPresence(rawValue: storedPresence) ?? .compact).showsFigure }

    /// Return ends the note (the keyboard would otherwise stay up over "Done" – a multi-line field has no other way out).
    private var noteBinding: Binding<String> {
        Binding(
            get: { player.note },
            set: { value in
                if value.contains("\n") {
                    player.note = value.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                    noteFocused = false
                } else {
                    player.note = value
                }
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                SessionCelebration(
                    symbol: player.completed ? "checkmark" : "leaf",
                    fill: player.completed ? 1 : max(0.1, player.progress),
                    // Saying it was saved is the note's job, once the save is confirmed.
                    title: Text(verbatim: player.completed ? tr("Session complete.", "Sitzung abgeschlossen.") : tr("Session ended.", "Sitzung beendet.")),
                    subtitle: Text(player.didLog || player.saveFailed || player.completed
                                   ? "\(TimeCode.short(player.sessionTime)) of \(player.spec.title)"
                                   : "Shorter than 30 seconds – not added to your journal.")
                )
                .padding(.top, 16)
                if player.didLog {
                    // Its own view: typing the note doesn't recount the journal for the streak.
                    CompletionStats()
                    savedNote
                    reflection
                } else if player.saveFailed {
                    saveFailedNote
                    reflection
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            SessionActionBar {
                Button {
                    app.closePlayer()
                } label: {
                    Text("Done")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(player.spec.palette.middle)
                .keyboardShortcut(.defaultAction)
                Button {
                    player.again()
                } label: {
                    Label { Text(verbatim: tr("Again", "Nochmal")) } icon: { Image(systemName: "arrow.counterclockwise") }
                        .lineLimit(1)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glass)
            }
            .frame(maxWidth: 560)
        }
    }

    /// The confirmed save: a small Maria (not in quiet presence) nods once next to the words. Solid surface, so it
    /// reads on any colour of the session's world.
    private var savedNote: some View {
        HStack(alignment: .center, spacing: Gap.s) {
            if showsFigure {
                BuddyFigure(pose: .happy, size: 56, halo: false)
                    .buddyNod(trigger: nodFor)
            }
            CompletionNote(title: tr("Your session is saved.", "Deine Sitzung ist erfasst."),
                           message: tr("You can still add a note.", "Du kannst noch eine Notiz ergänzen."))
        }
        .surfaceCard(padding: Gap.m)
        .frame(maxWidth: 440)
        // After the note is on screen, so the nod really plays – once for this entry (no sound, no extra haptic).
        .task(id: player.loggedEntry?.uuid) { nodFor = player.loggedEntry?.uuid }
    }

    /// The save failed: no success words – what happened, that the entry is still there, and a way to try again.
    private var saveFailedNote: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tone.errorText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: tr("Saving didn’t work. Your entry is still here.", "Das Speichern hat nicht geklappt. Deine Eingabe ist noch da."))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Tone.textPrimary)
                    if failedRetries > 0 {
                        Text(verbatim: tr("Still not saved – try again in a moment.", "Noch nicht gespeichert – versuch es gleich noch einmal."))
                            .font(.footnote)
                            .foregroundStyle(Tone.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button {
                if !player.retrySave() { failedRetries += 1 }
            } label: {
                Text(verbatim: tr("Save again", "Erneut speichern"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.secondaryAction)
        }
        .surfaceCard(padding: Gap.m)
        .frame(maxWidth: 440)
    }

    /// Mood after (only with the mood check-in on) and a note for the journal.
    private var reflection: some View {
        VStack(spacing: 12) {
            if moodCheckIn {
                Text("How do you feel now?").font(.title3.weight(.semibold))
                MoodPicker(mood: $player.moodAfter)
                if player.moodBefore > 0 && player.moodAfter > 0 {
                    // Noted, not judged: the same reply whether it went up or stayed.
                    Group {
                        if player.moodAfter >= player.moodBefore {
                            Text(verbatim: tr("Noted.", "Notiert."))
                        } else {
                            Text("That’s okay – rest isn’t a performance task.")
                        }
                    }
                    .font(.subheadline.italic())
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
                }
            }
            TextField("A note for your journal", text: noteBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .focused($noteFocused)
                .submitLabel(.done)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.12)))
        }
        .padding(18)
        .frame(maxWidth: 440)
        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// Streak and today's minutes after a saved session. Reads only the recent journal, not every entry ever made.
private struct CompletionStats: View {
    @Query private var logs: [SessionLog]

    init() {
        let since = Calendar.current.date(byAdding: .day, value: -730, to: Date()) ?? .distantPast
        _logs = Query(filter: #Predicate<SessionLog> { $0.startedAt >= since }, sort: \SessionLog.startedAt, order: .reverse)
    }

    var body: some View {
        let streak = Insights.currentStreak(days: Set(logs.map(\.startedAt)))
        let todayMinutes = Int(logs.filter { Calendar.current.isDateInToday($0.startedAt) }.reduce(0) { $0 + $1.durationSeconds } / 60)
        HStack(spacing: 0) {
            stat("\(streak)", streak == 1 ? "day streak" : "days streak", "flame.fill")
            Divider().frame(height: 34).overlay(.white.opacity(0.3))
            stat("\(todayMinutes)", "min today", "sun.max.fill")
        }
        .padding(.vertical, 12)
        .frame(maxWidth: 360)
        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, _ symbol: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption)
                Text(value).font(.timer(22, weight: .semibold))
            }
            Text(label).font(.caption).opacity(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
