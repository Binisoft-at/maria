import SwiftUI
import SwiftData
import MariaCore

/// Quick breathing session: choose a rhythm, a length, go.
struct BreatheSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @AppStorage("breathe.lastPattern") private var lastPattern = BreathPattern.coherent.notation
    @AppStorage("breathe.quick") private var quick = true
    @AppStorage("breathe.soundscape") private var soundscapeRaw = Soundscape.ocean.rawValue
    @State private var customText = ""
    @State private var cycles = 0

    private var pattern: BreathPattern { BreathPattern(string: lastPattern) ?? .coherent }

    /// Cycles are remembered per rhythm (4-7-8 is usually four breaths, coherent breathing many more).
    private static func cyclesKey(_ pattern: BreathPattern) -> String { "breathe.cycles.\(pattern.notation)" }

    private static func savedCycles(_ pattern: BreathPattern) -> Int {
        let saved = UserDefaults.standard.integer(forKey: cyclesKey(pattern))
        return saved > 0 ? saved : pattern.suggestedCycles
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    breathHero
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(BreathPattern.presets) { preset in
                            Button {
                                lastPattern = preset.pattern.notation
                                Haptics.play(.selection)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Image(systemName: preset.symbol).font(.title3)
                                    Text(preset.name).font(.displayTitle3)
                                    Text(preset.purpose).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    Text(preset.pattern.summary).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                                .padding(14)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(pattern == preset.pattern ? .regular.tint(Palette.ocean.middle.opacity(0.35)).interactive() : .regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            TextField("Custom pattern, e.g. 4-2-6-0", text: $customText)
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled()
                                #if os(iOS)
                                .keyboardType(.numbersAndPunctuation)
                                #endif
                                .submitLabel(.done)
                                .onSubmit(useCustomPattern)
                            Button("Use", action: useCustomPattern)
                                .disabled(BreathPattern(string: customText) == nil)
                        }
                        Picker("Version", selection: $quick.animation(.snappy)) {
                            Text("Quick").tag(true)
                            Text("Guided").tag(false)
                        }
                        .pickerStyle(.segmented)
                        Text(quick ? BreathingOptions.Mode.quick.detail : String(localized: "Arrive, breathe, settle – with a short opening and closing."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Stepper(value: $cycles, in: 1...200) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(cycles) cycles")
                                    .font(.headline.monospacedDigit())
                                    .contentTransition(.numericText())
                                Text("Breathing \(TimeCode.short(Double(cycles) * pattern.cycleDuration)) · in total \(TimeCode.short(spec.duration))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Picker("Background", selection: $soundscapeRaw) {
                            ForEach(Soundscape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                        }
                        BreathVoiceControl()
                    }
                    .padding(18)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .safeAreaInset(edge: .bottom) {
                Button(action: start) {
                    Label { Text(verbatim: tr("Start · \(TimeCode.short(spec.duration))", "Starten · \(TimeCode.short(spec.duration))")) } icon: {
                        Image(systemName: "play.fill")
                    }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.ocean.middle)
                .keyboardShortcut(.defaultAction)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle("Breathe")
            .inlineNavigationTitle()
            .onAppear { cycles = Self.savedCycles(pattern) }
            .onChange(of: lastPattern) { _, _ in cycles = Self.savedCycles(pattern) }
            .onChange(of: cycles) { _, value in
                if value > 0 { UserDefaults.standard.set(value, forKey: Self.cyclesKey(pattern)) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { saveToLibrary() } label: { Label("Save to library", systemImage: "tray.and.arrow.down") }
                }
            }
        }
    }

    private func useCustomPattern() {
        guard let p = BreathPattern(string: customText) else { return }
        lastPattern = p.notation
        Haptics.play(.selection)
    }

    private var presetName: String {
        BreathPattern.presets.first { $0.pattern == pattern }?.name ?? String(localized: "Your own rhythm")
    }

    /// The pattern as a living picture: ocean art, the breathing orb and the rhythm in words.
    private var breathHero: some View {
        ZStack {
            PracticeArt(seed: "breathe-\(pattern.notation)", palette: .ocean, motif: .waves, showsOrb: false)
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 6) {
                BreathPreview(pattern: pattern)
                    .frame(height: 190)
                Text(presetName)
                    .displayFont(28)
                    .contentTransition(.opacity)
                Text(pattern.summary)
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 22)
        }
        .frame(height: 320)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: Palette.ocean.top.opacity(0.25), radius: 20, y: 10)
        .animation(.easeInOut(duration: 0.35), value: pattern)
        .accessibilityElement(children: .combine)
    }

    private var spec: PracticeSpec {
        let p = pattern
        let name = BreathPattern.presets.first { $0.pattern == p }?.name ?? String(localized: "Custom \(p.notation)")
        return PracticeSpec.breathing(p, name: name, cycles: max(1, cycles), quick: quick, soundscape: Soundscape(rawValue: soundscapeRaw) ?? .ocean)
    }

    private func start() {
        let s = spec
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            app.play(spec: s, practice: LibraryService.practice(externalID: s.id, in: context), context: context)
        }
    }

    private func saveToLibrary() {
        LibraryService.apply(ImportBundle(practices: [spec]), source: .custom, in: context)
        app.show(String(localized: "Saved to your library"))
    }
}

/// Animated preview of a breathing pattern.
struct BreathPreview: View {
    let pattern: BreathPattern
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Paused while the app isn't in front.
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: pattern.cycleDuration * 100)
            let state = pattern.state(at: t)
            BreathOrb(scale: state.orbScale, palette: .ocean, size: 180)
                .overlay {
                    Text(state.phase.title)
                        .font(.display(20, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.25), radius: 6)
                }
        }
    }
}

/// Insight-Timer-style silent timer with interval bells.
struct TimerSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @AppStorage("timer.minutes") private var minutes = 15.0
    @AppStorage("timer.interval") private var interval = 5
    @AppStorage("timer.soundscape") private var soundscapeRaw = Soundscape.silence.rawValue
    @AppStorage("timer.intention") private var intention = ""
    @AppStorage("timer.warmup") private var warmup = 15

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        Text("\(Int(minutes))")
                            .font(.system(size: 72, weight: .thin, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("minutes").foregroundStyle(.secondary)
                        Slider(value: $minutes, in: 1...90, step: 1)
                        // Six chips don't fit an iPhone SE or mini row: scroll there instead of squeezing the numbers.
                        ViewThatFits(in: .horizontal) {
                            minuteChips
                            ScrollView(.horizontal, showsIndicators: false) { minuteChips }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                Section("Bells") {
                    Picker("Interval bell", selection: $interval) {
                        Text("None").tag(0)
                        ForEach([1, 2, 3, 5, 10, 15], id: \.self) { Text("Every \($0) min").tag($0) }
                    }
                    Picker("Settle-in time", selection: $warmup) {
                        Text("None").tag(0)
                        Text("15 s").tag(15)
                        Text("30 s").tag(30)
                        Text("1 min").tag(60)
                    }
                }
                Section("Background") {
                    Picker("Sound", selection: $soundscapeRaw) {
                        ForEach(Soundscape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                    }
                }
                Section {
                    TextField("Intention, spoken at the start (optional)", text: $intention, axis: .vertical)
                } footer: {
                    Text("Three bells close the session. Log sessions from other apps in the Journal.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Silent Timer")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Start") { start() }.keyboardShortcut(.defaultAction) }
            }
        }
    }

    private var minuteChips: some View {
        HStack {
            ForEach([5, 10, 15, 20, 30, 45], id: \.self) { m in
                Button("\(m)") { withAnimation { minutes = Double(m) } }
                    .buttonStyle(.glass)
            }
        }
    }

    private var spec: PracticeSpec {
        var segments: [Segment] = []
        if warmup > 0 {
            segments.append(Segment(kind: .speak, title: String(localized: "Settle in"), duration: TimeInterval(warmup), text: intention))
        }
        segments.append(Segment(kind: .timer, title: String(localized: "Silent sitting"), duration: minutes * 60, caption: String(localized: "Just sit. Return when you notice you've left."), bell: BellPlan(atStart: true, interval: interval > 0 ? TimeInterval(interval * 60) : nil)))
        return PracticeSpec(
            id: "timer-\(Int(minutes))",
            title: String(localized: "Silent Timer"),
            subtitle: String(localized: "\(Int(minutes)) min") + (interval > 0 ? " · " + String(localized: "bell every \(interval) min") : ""),
            kind: .timer,
            segments: segments,
            style: .meditative,
            soundscape: Soundscape(rawValue: soundscapeRaw) ?? .silence,
            palette: .sand,
            symbol: "timer"
        )
    }

    private func start() {
        let s = spec
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            app.play(spec: s, context: context)
        }
    }
}
