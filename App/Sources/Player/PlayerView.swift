import SwiftUI
import SwiftData
import MariaCore

struct PlayerView: View {
    @Bindable var player: PlayerModel
    @Environment(AppModel.self) private var app
    @State private var showEndConfirm = false
    @State private var dragOffset: CGFloat = 0
    @State private var chromeVisible = true
    @AppStorage(Prefs.moodCheckIn) private var moodCheckIn = true

    /// Controls are always visible except while a session is playing undisturbed.
    private var chromeShown: Bool { chromeVisible || player.phase != .playing }

    var body: some View {
        let spec = player.spec
        let palette = spec.palette
        ZStack {
            PracticeArt(seed: spec.id, palette: palette, motif: spec.artMotif, animated: player.phase == .playing, showsOrb: false)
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
                .opacity(player.eyesClosed ? 0.95 : (player.phase == .playing && !chromeVisible ? 0.22 : 0))
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 1.4), value: player.eyesClosed)
                .animation(.easeInOut(duration: 1.4), value: chromeVisible)

            if player.eyesClosed {
                eyesClosedOverlay(palette)
            } else {
                VStack(spacing: 0) {
                    topBar
                        .opacity(chromeShown ? 1 : 0)
                        .allowsHitTesting(chromeShown)
                    Spacer(minLength: 16)
                    center(palette)
                    Spacer(minLength: 16)
                    bottom(palette)
                }
                .padding(.horizontal, 26)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .offset(y: max(0, dragOffset))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            guard player.isActive else { return }
            withAnimation { player.eyesClosed.toggle() }
            Haptics.play(.light)
        }
        .onTapGesture { player.registerInteraction() }
        .gesture(swipeGesture)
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
            Button("End and save to journal") { player.finish(completed: false) }
            Button("End without saving", role: .destructive) { app.closePlayer(discard: true) }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text(player.listenedTime < 30 ? "Sessions shorter than 30 seconds aren’t saved." : "Saved sessions count for your streak and minutes.")
        }
        .background(keyboardShortcuts)
        #if os(iOS)
        .statusBarHidden(player.eyesClosed || !chromeShown)
        .persistentSystemOverlays(player.eyesClosed || !chromeShown ? .hidden : .automatic)
        #endif
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack {
            Button {
                if player.isActive { app.minimizePlayer() } else { app.closePlayer() }
            } label: {
                Image(systemName: player.isActive ? "chevron.down" : "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(player.isActive ? "Minimize" : "Close")
            Spacer()
            VStack(spacing: 2) {
                if let contextTitle = player.contextTitle {
                    Text(contextTitle).eyebrowStyle().opacity(0.75).lineLimit(1)
                }
                Text(player.isActive ? player.spec.title : "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer()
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
                Button { withAnimation { player.eyesClosed = true } } label: { Label("Eyes-closed mode", systemImage: "moon") }
                if player.isActive {
                    Divider()
                    Button(role: .destructive) { showEndConfirm = true } label: { Label("End session", systemImage: "stop.fill") }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Session options")
        }
    }

    // MARK: Center

    @ViewBuilder
    private func center(_ palette: Palette) -> some View {
        switch player.phase {
        case .ready:
            readyPanel(palette)
        case .preparing:
            VStack(spacing: 22) {
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 3)
                    Circle().trim(from: 0, to: player.prepareProgress)
                        .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut, value: player.prepareProgress)
                    Image(systemName: "waveform").font(.title)
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                }
                .frame(width: 110, height: 110)
                Text("Preparing \(app.voice.displayName(for: player.voiceChoice))’s voice")
                    .font(.display(26, weight: .regular))
                    .multilineTextAlignment(.center)
                Text("Only the first time – then it works offline.")
                    .font(.subheadline)
                    .opacity(0.75)
                Button {
                    player.startWithoutWaiting()
                } label: {
                    Label { Text(verbatim: tr("Start now", "Jetzt starten")) } icon: { Image(systemName: "play.fill") }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .padding(.top, 6)
                Text(verbatim: tr("Lines that aren’t ready yet use the Apple voice.", "Noch nicht fertige Sätze spricht die Apple-Stimme."))
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .opacity(0.6)
            }
        case .countdown(let n):
            VStack(spacing: 14) {
                Text("Settle in")
                    .font(.display(24, weight: .regular))
                    .opacity(0.8)
                Text("\(n)")
                    .font(.display(120, weight: .light))
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: n)
            }
            .contentShape(Rectangle())
            .onTapGesture { player.skipCountdown() }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(Text(verbatim: tr("Starts the session now", "Startet die Sitzung sofort")))
        case .playing, .paused:
            activeCenter(palette)
        case .finished:
            CompletionView(player: player)
        }
    }

    private func readyPanel(_ palette: Palette) -> some View {
        VStack(spacing: 26) {
            VStack(spacing: 10) {
                Text(player.spec.kind.title).eyebrowStyle().opacity(0.8)
                Text(player.spec.title)
                    .font(.display(40))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(player.spec.subtitle.isEmpty ? TimeCode.short(player.duration) : player.spec.subtitle)
                    .font(.headline)
                    .opacity(0.8)
            }
            if moodCheckIn {
                VStack(spacing: 12) {
                    Text("How are you arriving?")
                        .font(.system(.title3, design: .serif))
                    MoodPicker(mood: $player.moodBefore)
                }
                .padding(.vertical, 18)
                .padding(.horizontal, 22)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Menu {
                        Picker("Voice", selection: Binding(get: { player.voiceChoice }, set: { player.setVoice($0) })) {
                            ForEach(VoiceChoice.allCases) { Text(app.voice.displayName(for: $0)).tag($0) }
                        }
                    } label: {
                        Label(app.voice.displayName(for: player.voiceChoice), systemImage: "waveform")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 10)
                    }
                    .glassEffect(.clear.interactive(), in: .capsule)
                    Menu {
                        Picker("Background", selection: Binding(get: { player.soundscape }, set: { player.setSoundscape($0) })) {
                            ForEach(Soundscape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                        }
                    } label: {
                        Label(player.soundscape.title, systemImage: player.soundscape.symbol)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 10)
                    }
                    .glassEffect(.clear.interactive(), in: .capsule)
                }
            }
            if player.needsVoicePreparation {
                Label("The voice is generated once (needs internet).", systemImage: "arrow.down.circle")
                    .font(.caption).opacity(0.75)
            }
            Button {
                player.begin()
            } label: {
                Label("Begin", systemImage: "play.fill")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 36)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.glassProminent)
            .tint(palette.middle)
            .keyboardShortcut(.defaultAction)
            if let note = player.prepareNote {
                Text(note).font(.caption).opacity(0.75).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 520)
    }

    @ViewBuilder
    private func activeCenter(_ palette: Palette) -> some View {
        let segment = player.currentSegment
        let total = player.spec.segments.count
        VStack(spacing: 22) {
            if total > 1, let segment {
                Text("Part \(player.segmentIndex + 1) of \(total)  ·  \(segment.title.isEmpty ? segment.kind.title : segment.title)")
                    .eyebrowStyle()
                    .opacity(chromeShown ? 0.8 : 0.5)
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            if let breath = player.breath {
                BreathOrb(scale: breath.orbScale, palette: palette, size: 300)
                    .overlay {
                        VStack(spacing: 6) {
                            Text(breath.phase.title)
                                .font(.display(30))
                                .contentTransition(.opacity)
                                .animation(.easeInOut(duration: 0.4), value: breath.phase)
                            Text("\(Int(ceil(breath.remaining)))")
                                .font(.timer(22))
                                .opacity(0.75)
                                .contentTransition(.numericText(countsDown: true))
                        }
                    }
                    .onTapGesture { player.togglePlay() }
            } else if segment?.kind == .activity {
                VStack(spacing: 10) {
                    Text(TimeCode.clock(player.segmentRemaining))
                        .font(.timer(96, weight: .thin))
                        .contentTransition(.numericText(countsDown: true))
                    if let caption = segment?.caption, !caption.isEmpty {
                        Text(caption)
                            .font(.display(22, weight: .regular))
                            .multilineTextAlignment(.center)
                            .opacity(0.85)
                    }
                }
                .onTapGesture { player.togglePlay() }
            } else {
                VStack(spacing: 20) {
                    Text(segment?.title ?? "")
                        .font(.display(38))
                        .multilineTextAlignment(.center)
                        .contentTransition(.opacity)
                    if player.captionsOn && !player.currentLine.isEmpty {
                        Text(player.currentLine)
                            .font(.display(22, weight: .regular))
                            .italic()
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                            .opacity(0.88)
                            .frame(maxWidth: 560)
                            .id(player.currentLine)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    } else if let caption = segment?.caption, !caption.isEmpty {
                        Text(caption)
                            .font(.display(20, weight: .regular))
                            .multilineTextAlignment(.center)
                            .opacity(0.75)
                            .frame(maxWidth: 520)
                    }
                    Text(TimeCode.clock(player.segmentRemaining))
                        .font(.timer(17, weight: .medium))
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
        if player.isActive {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    TimelineBar(segments: player.spec.segments, palette: palette, currentIndex: player.segmentIndex, progress: player.segmentProgress, height: 4) { index in
                        player.jump(to: index)
                    }
                    HStack {
                        Text(TimeCode.clock(player.elapsed))
                        Spacer()
                        Text("−" + TimeCode.clock(player.remaining))
                    }
                    .font(.timer(12, weight: .medium))
                    .opacity(0.7)
                }
                .frame(maxWidth: 620)
                .opacity(chromeShown ? 1 : 0.35)
                GlassEffectContainer(spacing: 26) {
                    HStack(spacing: 30) {
                        Button { player.skipBack() } label: {
                            Image(systemName: "backward.end.fill").font(.title3).frame(width: 56, height: 56)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Previous part")
                        Button { player.togglePlay() } label: {
                            Image(systemName: player.phase == .playing ? "pause.fill" : "play.fill")
                                .font(.title)
                                .frame(width: 80, height: 80)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.circle)
                        .tint(palette.middle)
                        .accessibilityLabel(player.phase == .playing ? "Pause" : "Play")
                        Button { player.skipForward() } label: {
                            Image(systemName: "forward.end.fill").font(.title3).frame(width: 56, height: 56)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Next part")
                    }
                }
                .opacity(chromeShown ? 1 : 0)
                .allowsHitTesting(chromeShown)
                // Ending early is always one tap away: then save to the journal or discard.
                Button { showEndConfirm = true } label: {
                    Label("End session", systemImage: "stop.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .opacity(chromeShown ? 1 : 0)
                .allowsHitTesting(chromeShown)
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 1.2).onEnded { _ in showEndConfirm = true })
        }
    }

    // MARK: Eyes closed

    private func eyesClosedOverlay(_ palette: Palette) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let scale = player.breath?.orbScale ?? (0.75 + 0.1 * sin(t * 2 * .pi / 8))
            VStack(spacing: 18) {
                Circle()
                    .fill(palette.bottom.opacity(0.35))
                    .frame(width: 70, height: 70)
                    .scaleEffect(scale)
                Text(player.currentSegment?.title ?? "")
                    .font(.system(.footnote, design: .serif))
                    .foregroundStyle(.white.opacity(0.35))
                Text("−" + TimeCode.clock(player.remaining))
                    .font(.timer(12))
                    .foregroundStyle(.white.opacity(0.25))
            }
        }
        .onTapGesture { withAnimation { player.registerInteraction() } }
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
                    if dy > 140 {
                        if player.isActive { app.minimizePlayer() } else { app.closePlayer() }
                    }
                } else if player.isActive {
                    if dx < -60 { player.skipForward(); Haptics.play(.light) }
                    if dx > 60 { player.skipBack(); Haptics.play(.light) }
                }
            }
    }

    /// Hidden buttons that provide keyboard shortcuts (space, arrows, escape) on Mac and iPad.
    /// Not on the completion screen: there space and arrows belong to the journal note.
    private var keyboardShortcuts: some View {
        ZStack {
            if player.phase != .finished {
                Button("") { player.togglePlay() }.keyboardShortcut(.space, modifiers: [])
                Button("") { player.skipForward() }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { player.skipBack() }.keyboardShortcut(.leftArrow, modifiers: [])
            }
            Button("") { if player.isActive { app.minimizePlayer() } else { app.closePlayer() } }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}

struct CompletionView: View {
    @Bindable var player: PlayerModel
    @Environment(AppModel.self) private var app
    @State private var ring: Double = 0
    @FocusState private var noteFocused: Bool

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
        VStack(spacing: 24) {
            if !noteFocused {
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: ring)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: player.completed ? "checkmark" : "leaf")
                        .font(.system(size: 34, weight: .light))
                        .symbolEffect(.bounce, value: ring)
                }
                .frame(width: 96, height: 96)
                .onAppear { withAnimation(.easeInOut(duration: 1.4).delay(0.2)) { ring = player.completed ? 1 : max(0.1, player.progress) } }
            }
            VStack(spacing: 8) {
                Text(player.completed ? "Well done." : (player.didLog ? "Session saved." : "Session ended."))
                    .font(.display(42))
                Text(player.didLog || player.completed
                     ? "\(TimeCode.short(player.sessionTime)) of \(player.spec.title)"
                     : "Shorter than 30 seconds – not added to your journal.")
                    .font(.system(.headline, design: .serif))
                    .opacity(0.85)
                    .multilineTextAlignment(.center)
            }
            if player.didLog {
                if !noteFocused {
                    // Its own view: typing the note doesn't recount the whole journal for the streak.
                    CompletionStats()
                }
                VStack(spacing: 12) {
                    Text("How do you feel now?").font(.system(.title3, design: .serif))
                    MoodPicker(mood: $player.moodAfter)
                    if player.moodBefore > 0 && player.moodAfter > 0 {
                        let delta = player.moodAfter - player.moodBefore
                        Text(delta > 0 ? "Lighter than when you arrived." : delta == 0 ? "Steady." : "That’s okay – rest isn’t a performance task.")
                            .font(.system(.subheadline, design: .serif)).italic()
                            .opacity(0.85)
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
            HStack(spacing: 14) {
                Button {
                    app.closePlayer()
                } label: {
                    Text("Done").font(.headline).padding(.horizontal, 28).padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(player.spec.palette.middle)
                .keyboardShortcut(.defaultAction)
                Button {
                    player.prepareAgain()
                } label: {
                    Label("Again", systemImage: "arrow.counterclockwise").padding(.vertical, 8)
                }
                .buttonStyle(.glass)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: noteFocused)
    }
}

/// Streak and today's minutes after a saved session.
private struct CompletionStats: View {
    @Query(sort: \SessionLog.startedAt, order: .reverse) private var logs: [SessionLog]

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
    }
}
