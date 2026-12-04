import SwiftUI
import SwiftData
import MariaCore

struct PlayerView: View {
    @Bindable var player: PlayerModel
    @Environment(AppModel.self) private var app
    @State private var showEndConfirm = false
    @State private var dragOffset: CGFloat = 0
    @AppStorage(Prefs.moodCheckIn) private var moodCheckIn = true

    var body: some View {
        let palette = player.spec.palette
        ZStack {
            MariaBackdrop(palette: palette, energy: player.phase == .playing ? 0.9 : 0.35)
            Color.black.opacity(player.eyesClosed ? 0.94 : 0).ignoresSafeArea()
                .animation(.easeInOut(duration: 1.2), value: player.eyesClosed)

            if player.eyesClosed {
                eyesClosedOverlay(palette)
            } else {
                VStack(spacing: 0) {
                    topBar(palette)
                    Spacer(minLength: 12)
                    center(palette)
                    Spacer(minLength: 12)
                    bottom(palette)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .foregroundStyle(palette.ink)
                .transition(.opacity)
            }
        }
        .offset(y: max(0, dragOffset))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            guard player.isActive else { return }
            withAnimation { player.eyesClosed.toggle() }
            Haptics.play(.light)
        }
        .onTapGesture { player.registerInteraction() }
        .gesture(swipeGesture)
        .confirmationDialog("End this session?", isPresented: $showEndConfirm, titleVisibility: .visible) {
            Button("End and save to journal") { player.finish(completed: false) }
            Button("Discard (don’t save)", role: .destructive) { app.closePlayer(discard: true) }
            Button("Keep going", role: .cancel) {}
        }
        .background(keyboardShortcuts)
        #if os(iOS)
        .statusBarHidden(player.eyesClosed)
        .persistentSystemOverlays(player.eyesClosed ? .hidden : .automatic)
        #endif
    }

    // MARK: Pieces

    private func topBar(_ palette: Palette) -> some View {
        HStack {
            Button {
                if player.isActive { app.minimizePlayer() } else { app.closePlayer() }
            } label: {
                Image(systemName: player.isActive ? "chevron.down" : "xmark")
                    .font(.headline)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(player.isActive ? "Minimize" : "Close")
            Spacer()
            VStack(spacing: 2) {
                Text(player.spec.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let contextTitle = player.contextTitle {
                    Text(contextTitle).font(.caption).opacity(0.75).lineLimit(1)
                }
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
                Toggle(isOn: $player.captionsOn) { Label("Captions", systemImage: "captions.bubble") }
                Button { withAnimation { player.eyesClosed = true } } label: { Label("Eyes-closed mode", systemImage: "moon") }
                if player.isActive {
                    Divider()
                    Button(role: .destructive) { showEndConfirm = true } label: { Label("End session", systemImage: "stop.fill") }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Session options")
        }
    }

    @ViewBuilder
    private func center(_ palette: Palette) -> some View {
        switch player.phase {
        case .ready:
            readyPanel(palette)
        case .preparing:
            VStack(spacing: 18) {
                ZStack {
                    Circle().stroke(.white.opacity(0.2), lineWidth: 6)
                    Circle().trim(from: 0, to: player.prepareProgress)
                        .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut, value: player.prepareProgress)
                    Image(systemName: "waveform").font(.largeTitle)
                }
                .frame(width: 120, height: 120)
                Text("Preparing \(app.voice.displayName(for: player.voiceChoice))’s voice…")
                    .font(.headline)
                Text("Only the first time – then it works offline.").font(.subheadline).opacity(0.75)
            }
        case .countdown(let n):
            Text("\(n)")
                .font(.system(size: 120, weight: .thin, design: .rounded))
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: n)
        case .playing, .paused:
            activeCenter(palette)
        case .finished:
            CompletionView(player: player)
        }
    }

    private func readyPanel(_ palette: Palette) -> some View {
        VStack(spacing: 22) {
            Image(systemName: player.spec.symbol)
                .font(.system(size: 54, weight: .light))
            VStack(spacing: 6) {
                Text(player.spec.title)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(player.spec.subtitle.isEmpty ? TimeCode.short(player.duration) : player.spec.subtitle)
                    .font(.headline).opacity(0.8)
            }
            if moodCheckIn {
                VStack(spacing: 10) {
                    Text("How do you feel right now?").font(.subheadline).opacity(0.85)
                    MoodPicker(mood: $player.moodBefore, compact: true)
                }
                .padding(16)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            if player.needsVoicePreparation {
                Label("\(app.voice.displayName(for: player.voiceChoice)) will be generated once (needs internet).", systemImage: "arrow.down.circle")
                    .font(.caption).opacity(0.8)
                    .multilineTextAlignment(.center)
            }
            Button {
                player.begin()
            } label: {
                Label("Begin", systemImage: "play.fill")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 30)
                    .padding(.vertical, 8)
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
        VStack(spacing: 22) {
            if let breath = player.breath {
                BreathOrb(scale: breath.orbScale, palette: palette)
                    .overlay {
                        VStack(spacing: 4) {
                            Text(breath.phase.title)
                                .font(.system(size: 26, weight: .semibold, design: .rounded))
                            Text("\(Int(ceil(breath.remaining)))")
                                .font(.title3.monospacedDigit())
                                .opacity(0.75)
                                .contentTransition(.numericText(countsDown: true))
                        }
                    }
                    .onTapGesture { player.togglePlay() }
            } else if segment?.kind == .activity {
                VStack(spacing: 10) {
                    Text(segment?.title ?? "")
                        .font(.title2.weight(.semibold))
                    Text(TimeCode.clock(player.segmentRemaining))
                        .font(.system(size: 84, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                    if let caption = segment?.caption, !caption.isEmpty {
                        Text(caption).font(.headline).opacity(0.8).multilineTextAlignment(.center)
                    }
                }
                .onTapGesture { player.togglePlay() }
            } else {
                RestHalo(palette: palette, progress: player.segmentProgress)
                    .overlay {
                        VStack(spacing: 8) {
                            Text(segment?.title ?? "")
                                .font(.system(size: 28, weight: .semibold, design: .rounded))
                                .multilineTextAlignment(.center)
                            Text(TimeCode.clock(player.segmentRemaining))
                                .font(.headline.monospacedDigit())
                                .opacity(0.7)
                        }
                        .padding(30)
                    }
                    .onTapGesture { player.togglePlay() }
                if let caption = segment?.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .opacity(0.85)
                        .frame(maxWidth: 520)
                }
            }
            if player.phase == .paused {
                Label("Paused", systemImage: "pause.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .glassEffect(.clear, in: .capsule)
            }
        }
    }

    @ViewBuilder
    private func bottom(_ palette: Palette) -> some View {
        if player.isActive {
            VStack(spacing: 16) {
                if player.captionsOn && !player.currentLine.isEmpty {
                    Text(player.currentLine)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .opacity(0.85)
                        .frame(maxWidth: 560)
                        .transition(.opacity)
                        .id(player.currentLine)
                }
                TimelineBar(segments: player.spec.segments, palette: palette, currentIndex: player.segmentIndex, progress: player.segmentProgress, height: 6) { index in
                    player.jump(to: index)
                }
                .frame(maxWidth: 620)
                HStack {
                    Text(TimeCode.clock(player.elapsed)).monospacedDigit()
                    Spacer()
                    Text("−" + TimeCode.clock(player.remaining)).monospacedDigit()
                }
                .font(.caption)
                .opacity(0.75)
                .frame(maxWidth: 620)
                GlassEffectContainer(spacing: 24) {
                    HStack(spacing: 28) {
                        Button { player.skipBack() } label: {
                            Image(systemName: "backward.end.fill").font(.title2).frame(width: 56, height: 56)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Previous part")
                        Button { player.togglePlay() } label: {
                            Image(systemName: player.phase == .playing ? "pause.fill" : "play.fill")
                                .font(.largeTitle)
                                .frame(width: 84, height: 84)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.circle)
                        .tint(palette.middle)
                        .accessibilityLabel(player.phase == .playing ? "Pause" : "Play")
                        Button { player.skipForward() } label: {
                            Image(systemName: "forward.end.fill").font(.title2).frame(width: 56, height: 56)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Next part")
                    }
                }
                Text("Double-tap for eyes-closed mode · swipe to skip · hold to end")
                    .font(.caption2)
                    .opacity(0.55)
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 1.2).onEnded { _ in showEndConfirm = true })
        }
    }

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
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.35))
                Text("−" + TimeCode.clock(player.remaining))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.25))
            }
        }
        .onTapGesture { withAnimation { player.registerInteraction() } }
    }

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
    private var keyboardShortcuts: some View {
        ZStack {
            Button("") { player.togglePlay() }.keyboardShortcut(.space, modifiers: [])
            Button("") { player.skipForward() }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { player.skipBack() }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { if player.isActive { app.minimizePlayer() } else { app.closePlayer() } }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}

struct CompletionView: View {
    @Bindable var player: PlayerModel
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: player.completed ? "checkmark.seal" : "leaf")
                .font(.system(size: 54, weight: .light))
                .symbolEffect(.bounce, value: player.completed)
            Text(player.completed ? "Well done" : (player.didLog ? "Session saved" : "Session ended"))
                .font(.system(size: 32, weight: .bold, design: .rounded))
            Text(player.didLog || player.completed ? "\(TimeCode.short(player.elapsed)) of \(player.spec.title)" : "Shorter than 30 seconds – not added to your journal.")
                .font(.headline).opacity(0.8)
                .multilineTextAlignment(.center)
            if player.didLog {
            VStack(spacing: 10) {
                Text("How do you feel now?").font(.subheadline).opacity(0.85)
                MoodPicker(mood: $player.moodAfter, compact: true)
                if player.moodBefore > 0 && player.moodAfter > 0 {
                    let delta = player.moodAfter - player.moodBefore
                    Text(delta > 0 ? "Lighter by \(delta) ✦" : delta == 0 ? "Steady" : "That's okay – rest isn't a performance task.")
                        .font(.caption).opacity(0.8)
                }
                TextField("A note for your journal (optional)", text: $player.note, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.12)))
            }
            .padding(18)
            .frame(maxWidth: 440)
            .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            HStack(spacing: 14) {
                Button {
                    app.closePlayer()
                } label: {
                    Text("Done").font(.headline).padding(.horizontal, 24).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(player.spec.palette.middle)
                .keyboardShortcut(.defaultAction)
                Button {
                    player.prepareAgain()
                } label: {
                    Label("Again", systemImage: "arrow.counterclockwise").padding(.vertical, 6)
                }
                .buttonStyle(.glass)
            }
        }
    }
}
