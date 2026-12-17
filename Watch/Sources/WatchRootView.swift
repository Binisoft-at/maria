import SwiftUI
import SwiftData
import WatchKit
import MariaCore

struct WatchRootView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Practice> { $0.isFavorite && !$0.isArchived }, sort: \Practice.title) private var favorites: [Practice]
    @Query(sort: \SessionLog.startedAt, order: .reverse) private var logs: [SessionLog]
    @AppStorage("watch.goal") private var goal = 15
    @AppStorage("health.enabled") private var healthEnabled = false
    @AppStorage(WatchSound.enabledKey) private var soundOn = true
    @AppStorage(WatchSound.voiceKey) private var voiceOn = true
    @AppStorage(WatchSound.chimesKey) private var chimesOn = false
    @AppStorage(WatchSound.headphonesKey) private var headphones = false
    @AppStorage(WatchSound.volumeKey) private var volume = 1.0
    @AppStorage(WatchBreatheSetup.everyCycleKey) private var voiceEveryBreath = true
    @AppStorage(HeartRateMonitor.enabledKey) private var measurePulse = true
    @State private var session: WatchSessionModel?
    @State private var routineRun: WatchRoutineModel?
    /// Bumped when a routine or a recording arrived from the iPhone – an incantation may be playable now.
    @State private var routineTick = 0

    /// A run takes the place of the home screen – no sheet or full-screen cover, so there is no system close button
    /// that could end it by accident, and the time stays visible top right. Back home when it is closed.
    var body: some View {
        Group {
            if let model = routineRun {
                NavigationStack {
                    WatchRoutineView(model: model) { routineRun = nil }
                }
                .id(model.id)
                .transition(.opacity)
            } else if let model = session {
                NavigationStack {
                    WatchSessionView(model: model, onClose: { session = nil }, onAgain: { again(model) })
                }
                // "Again" brings a new model: a new run with its own pages and start.
                .id(model.id)
                .transition(.opacity)
            } else {
                home
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: routineRun?.id)
        .animation(.easeInOut(duration: 0.3), value: session?.id)
    }

    private var home: some View {
        NavigationStack {
            List {
                // The morning routine first: one tap starts it (check steps run right away).
                if !morning.activeSteps.isEmpty {
                    Section {
                        Button {
                            startRoutine()
                        } label: {
                            RoutineHero(routine: morning, streak: routineStreak, doneToday: routineDoneToday)
                        }
                        .listRowBackground(RoutineHero.background)
                    }
                }
                // Your prayers (imported on the iPhone): one tap starts one.
                if !prayers.isEmpty {
                    Section {
                        ForEach(prayers) { prayer in
                            Button { startRoutine(prayer) } label: { prayerRow(prayer) }
                        }
                    } header: {
                        Text(verbatim: tr("Prayers", "Gebete"))
                    }
                }
                // Your incantations (recordings sent by the iPhone): one tap plays one.
                if !incantations.isEmpty {
                    Section {
                        ForEach(incantations) { incantation in
                            let ready = soundOn && RoutineStore.shared.isPlayable(incantation)
                            Button { startRoutine(incantation) } label: { incantationRow(incantation, ready: ready) }
                                .disabled(!ready)
                        }
                    } header: {
                        Text(verbatim: tr("Incantations", "Incantations"))
                    }
                    .id(routineTick)
                }
                Section {
                    // Breathing first: the most used breathing of the last two weeks – tap, then Start.
                    NavigationLink {
                        WatchBreatheSetup(preset: favoriteBreathing) { startBreathing($0) }
                    } label: {
                        BreatheHero(preset: favoriteBreathing, streak: breathingStreak)
                    }
                    NavigationLink {
                        WatchBreathePicker { startBreathing($0) }
                    } label: {
                        Label("Other breathing", systemImage: "wind")
                    }
                }
                Section {
                    TodayRing(seconds: todaySeconds, goalMinutes: goal, streak: streak)
                        .listRowBackground(Color.clear)
                }
                Section("Breaks") {
                    startRow("Short Ultra-Rest", "8 min", "cup.and.saucer", .stillwater) { WatchLibrary.builtIn("ultra-rest-short") }
                    startRow("Long Ultra-Rest", "16 min", "cup.and.saucer.fill", .stillwater) { WatchLibrary.builtIn("ultra-rest-long") }
                }
                Section("Now") {
                    NavigationLink {
                        WatchTimerPicker { start($0) }
                    } label: {
                        Label("Silent timer", systemImage: "timer")
                    }
                    NavigationLink {
                        WatchLibraryView { spec in
                            start(spec, practice: LibraryService.practice(externalID: spec.id, in: context))
                        }
                    } label: {
                        Label("Library", systemImage: "books.vertical")
                    }
                    NavigationLink {
                        WatchQuickLogView()
                    } label: {
                        Label("Log a session", systemImage: "plus.circle")
                    }
                }
                if !favorites.isEmpty {
                    Section("Favorites") {
                        ForEach(favorites) { practice in
                            Button {
                                start(practice.spec, practice: practice)
                            } label: {
                                HStack {
                                    Image(systemName: practice.symbol).foregroundStyle(practice.palette.tint)
                                    VStack(alignment: .leading) {
                                        Text(practice.title).lineLimit(2)
                                        Text(practice.durationText).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                if !logs.isEmpty {
                    Section("Recent") {
                        ForEach(logs.prefix(5)) { log in
                            VStack(alignment: .leading) {
                                Text(log.title).font(.footnote).lineLimit(1)
                                Text("\(TimeCode.minutes(log.durationSeconds)) · \(log.startedAt.formatted(.relative(presentation: .named)))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                WatchSyncSection()
                Section {
                    Toggle("Sound", isOn: $soundOn)
                    if soundOn {
                        Toggle("Voice guidance", isOn: $voiceOn)
                        if voiceOn {
                            LabeledContent("Voice", value: voiceStatus)
                        }
                        if voiceOn {
                            // The voice says every inhale and exhale – or only the first two breaths.
                            Toggle(isOn: $voiceEveryBreath) {
                                Text(verbatim: tr("Voice on every breath", "Stimme bei jedem Atemzug"))
                            }
                        }
                        Toggle("Breath chimes", isOn: $chimesOn)
                        Toggle("AirPods", isOn: $headphones)
                        // Maria's voice and bowls below the watch's own volume (e.g. a quiet morning); from the next session.
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: tr("Volume", "Lautstärke"))
                            Slider(value: $volume, in: 0.1...1, step: 0.1)
                                .accessibilityLabel(Text(verbatim: tr("Volume", "Lautstärke")))
                        }
                    }
                } header: {
                    Text("Sound")
                } footer: {
                    Text(headphones ? "Sessions ask for your AirPods or headphones when they start." : "Voice and singing bowls play on the watch speaker. Lines you have generated on the iPhone play here in the same voice.")
                }
                Section("Settings") {
                    Stepper("Goal \(goal) min", value: $goal, in: 5...120, step: 5)
                    Toggle("Apple Health", isOn: $healthEnabled)
                        .onChange(of: healthEnabled) { _, on in
                            if on { Task { _ = await HealthService.shared.requestAuthorization() } }
                        }
                    Toggle(tr("Measure heart rate", "Puls messen"), isOn: $measurePulse)
                        .onChange(of: measurePulse) { _, on in
                            if on { Task { await HeartRateMonitor.requestAuthorizationIfNeeded() } }
                        }
                }
            }
            .navigationTitle("Maria")
            .onChange(of: SyncMonitor.shared.importCount) { _, _ in
                LibraryService.deduplicate(context)
            }
            // A routine reminder tapped on the watch (it may also have launched the app).
            .onReceive(NotificationCenter.default.publisher(for: .mariaWatchOpenRoutine)) { _ in openPendingRoutine() }
            .onAppear { openPendingRoutine() }
            .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in routineTick += 1 }
            // Asks once for the pulse during sessions (before the first one, not in the middle of it).
            .task { await HeartRateMonitor.requestAuthorizationIfNeeded() }
        }
    }

    private var morning: Routine { RoutineStore.shared.morning }

    private var prayers: [Routine] {
        RoutineStore.shared.prayers.filter { !($0.prayerStep?.prayer.parts.isEmpty ?? true) }
    }

    private var incantations: [Routine] {
        RoutineStore.shared.incantations.filter { !($0.audioStep?.affirmations.isEmpty ?? true) }
    }

    private func incantationRow(_ incantation: Routine, ready: Bool) -> some View {
        let start = Calendar.current.startOfDay(for: Date())
        let id = incantation.logID
        let done = logs.contains { $0.practiceExternalID == id && $0.completed && $0.startedAt >= start }
        let caption: String
        if !soundOn {
            caption = tr("Sound is off", "Ton ist aus")
        } else if !ready {
            caption = tr("Coming from your iPhone …", "Kommt vom iPhone …")
        } else {
            caption = TimeCode.minutes(incantation.estimatedSeconds)
        }
        return HStack(spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "megaphone.fill")
                .foregroundStyle(done ? Color.green : Color.yellow)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: incantation.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: done ? tr("done today", "heute erledigt") : ""))
    }

    private func prayerRow(_ prayer: Routine) -> some View {
        let start = Calendar.current.startOfDay(for: Date())
        let id = prayer.logID
        let done = logs.contains { $0.practiceExternalID == id && $0.completed && $0.startedAt >= start }
        return HStack(spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "hands.sparkles")
                .foregroundStyle(done ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: prayer.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: TimeCode.minutes(prayer.estimatedSeconds))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: done ? tr("done today", "heute erledigt") : ""))
    }

    /// Days with the routine done (any device – the journal syncs).
    private var routineDays: [Date] {
        let id = morning.logID
        return logs.filter { $0.practiceExternalID == id && $0.completed }.map(\.startedAt)
    }

    private var routineStreak: Int { Insights.currentStreak(days: Set(routineDays)) }

    private var routineDoneToday: Bool {
        let start = Calendar.current.startOfDay(for: Date())
        return routineDays.contains { $0 >= start }
    }

    /// The morning routine – or a prayer or incantation of your lists.
    private func startRoutine(_ chosen: Routine? = nil) {
        guard session == nil, routineRun == nil else { return }
        let routine = RoutineStore.shared.resolved(chosen ?? RoutineStore.shared.morning)
        guard !routine.activeSteps.isEmpty else { return }
        routineRun = WatchRoutineModel(routine: routine, context: context)
    }

    private func openPendingRoutine() {
        guard WatchNotifications.routinePending else { return }
        WatchNotifications.routinePending = false
        startRoutine()
    }

    private var voiceStatus: String {
        let clips = WatchBridge.clipCount
        if WatchBridge.setup?.usesElevenLabs == true, clips > 0 { return String(localized: "iPhone · \(clips) lines") }
        return "Apple"
    }

    private var todaySeconds: Double {
        let start = Calendar.current.startOfDay(for: Date())
        return logs.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.durationSeconds }
    }

    private var streak: Int {
        Insights.currentStreak(days: Set(logs.map(\.startedAt)))
    }

    /// Days in a row with at least one breathing session (iPhone or watch).
    private var breathingStreak: Int {
        let breathing = PracticeKind.breathing.rawValue
        return Insights.currentStreak(days: Set(logs.filter { $0.kindRaw == breathing }.map(\.startedAt)))
    }

    /// The breathing used most in the last 14 days (iPhone and watch), Coherent until there is one.
    private var favoriteBreathing: NamedBreathPattern {
        let since = Date().addingTimeInterval(-15 * 86_400)
        let uses = logs.prefix(while: { $0.startedAt >= since }).compactMap { log -> BreathingFavorite.Use? in
            guard let pattern = BreathingFavorite.pattern(forPracticeID: log.practiceExternalID, library: WatchLibrary.builtIns) else {
                return nil
            }
            return BreathingFavorite.Use(pattern: pattern, date: log.startedAt)
        }
        return BreathingFavorite.favorite(from: uses) ?? BreathPattern.presets[0]
    }

    /// Breathing from the watch: 3-second countdown, then straight into the first inhale.
    private func startBreathing(_ spec: PracticeSpec) {
        session = WatchSessionModel(spec: spec, practice: nil, context: context, countdown: 3, cueCycles: WatchBreatheSetup.cueCycles)
    }

    private func startRow(_ title: LocalizedStringKey, _ subtitle: LocalizedStringKey, _ symbol: String, _ palette: Palette, spec: @escaping () -> PracticeSpec?) -> some View {
        Button {
            if let s = spec() {
                start(s, practice: LibraryService.practice(externalID: s.id, in: context))
            }
        } label: {
            HStack {
                Image(systemName: symbol).font(.title3).foregroundStyle(palette.tint)
                VStack(alignment: .leading) {
                    Text(title)
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func start(_ spec: PracticeSpec, practice: Practice? = nil) {
        // Quick mode and own cycles chosen on the iPhone apply here too.
        let chosen = spec.hasBreathing ? spec.applying(WatchBridge.breathingOptions(for: spec.id)) : spec
        session = WatchSessionModel(spec: chosen, practice: practice, context: context, cueCycles: WatchBreatheSetup.cueCycles)
    }

    /// The same session once more from its summary – same practice, cycles, countdown and spoken cues.
    private func again(_ finished: WatchSessionModel) {
        session = WatchSessionModel(spec: finished.spec, practice: finished.practice, context: context,
                                    countdown: finished.countdownSeconds, cueCycles: finished.cueCycles)
    }
}

/// Its own view: sync events re-render just these rows, not the whole list (which walks the journal).
struct WatchSyncSection: View {
    var body: some View {
        Section("iCloud") {
            LabeledContent("Upload", value: SyncMonitor.shared.line(SyncMonitor.shared.lastExport))
            LabeledContent("Download", value: SyncMonitor.shared.line(SyncMonitor.shared.lastImport))
            if let error = SyncMonitor.shared.currentProblem {
                Text(error).font(.caption2).foregroundStyle(.orange)
            }
        }
    }
}

struct TodayRing: View {
    let seconds: Double
    let goalMinutes: Int
    let streak: Int

    var body: some View {
        let fraction = min(1, seconds / Double(max(1, goalMinutes) * 60))
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(Palette.stillwater.middle.opacity(0.25), lineWidth: 7)
                Circle().trim(from: 0, to: fraction)
                    .stroke(Palette.stillwater.bottom, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(seconds / 60))").font(.headline.monospacedDigit())
            }
            .frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 2) {
                Text("of \(goalMinutes) min today").font(.footnote)
                Label("\(streak) day streak", systemImage: "flame.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }
}

struct WatchBreathePicker: View {
    let onStart: (PracticeSpec) -> Void

    var body: some View {
        List {
            ForEach(BreathPattern.presets) { preset in
                NavigationLink {
                    WatchBreatheSetup(preset: preset, onStart: onStart)
                } label: {
                    VStack(alignment: .leading) {
                        Label(preset.name, systemImage: preset.symbol)
                        Text(preset.pattern.summary).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Breathe")
    }
}

/// The morning routine at the top of the watch: streak, done today and about how long it takes.
struct RoutineHero: View {
    let routine: Routine
    let streak: Int
    let doneToday: Bool

    /// A sunrise behind the row, so it stands out from the rest of the list.
    static var background: some View {
        let sunrise = LinearGradient(colors: [Color(hue: 0.08, saturation: 0.75, brightness: 0.55),
                                              Color(hue: 0.96, saturation: 0.6, brightness: 0.32)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
        return RoundedRectangle(cornerRadius: 22, style: .continuous).fill(sunrise)
    }

    var body: some View {
        let steps = routine.activeSteps.count
        let minutes = max(1, Int((routine.estimatedSeconds / 60).rounded()))
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(.white.opacity(0.18))
                Image(systemName: doneToday ? "checkmark" : "sunrise.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(doneToday ? Color.green : Color.yellow)
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: routine.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(verbatim: tr("\(steps) steps · about \(minutes) min", "\(steps) Schritte · ca. \(minutes) Min."))
                    .font(.caption2)
                    .opacity(0.85)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if streak > 0 || doneToday {
                    HStack(spacing: 6) {
                        if streak > 0 {
                            Label {
                                Text(verbatim: "\(streak)")
                            } icon: {
                                Image(systemName: "flame.fill")
                            }
                            .foregroundStyle(.orange)
                        }
                        if doneToday {
                            Label {
                                Text(verbatim: tr("Done today", "Heute erledigt"))
                            } icon: {
                                Image(systemName: "checkmark.circle.fill")
                            }
                            .foregroundStyle(.green)
                        }
                    }
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: tr("Starts the routine", "Startet die Routine")))
    }
}

/// The breathing card at the top of the watch.
struct BreatheHero: View {
    let preset: NamedBreathPattern
    let streak: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: preset.symbol)
                .font(.title2)
                .foregroundStyle(Palette.ocean.tint)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Breathe").font(.headline)
                Text(preset.name)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if streak > 0 {
                    Label("\(streak)", systemImage: "flame.fill")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Cycles with − / +, a quick choice or the crown, then Start: no intro – a 3-second countdown and straight into the
/// first inhale.
struct WatchBreatheSetup: View {
    static let everyCycleKey = "watch.breathe.everyCycle"

    /// Spoken breath cues: every cycle (the default) or just the first two.
    static var cueCycles: Int { WatchSound.bool(everyCycleKey, default: true) ? Int.max : 2 }
    static let quickCycles = [3, 5, 10, 20]

    let preset: NamedBreathPattern
    let onStart: (PracticeSpec) -> Void
    @State private var cycles = 4.0
    @FocusState private var crownOnCycles: Bool
    @AppStorage(WatchBreatheSetup.everyCycleKey) private var everyCycle = true

    private var key: String { "watch.breathe.cycles.\(preset.id)" }

    private func setCycles(_ value: Int) {
        let clamped = Double(min(60, max(1, value)))
        guard clamped != cycles else { return }
        withAnimation(.snappy) { cycles = clamped }
        WKInterfaceDevice.current().play(.click)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button { setCycles(Int(cycles) - 1) } label: { Image(systemName: "minus").font(.headline) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .frame(width: 40, height: 40)
                        .disabled(cycles <= 1)
                        .accessibilityLabel(Text(verbatim: tr("One cycle less", "Ein Zyklus weniger")))
                    // The crown turns the number (tap it if the crown scrolls instead).
                    Text(verbatim: "\(Int(cycles))")
                        .font(.system(size: 42, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .frame(minWidth: 56)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(crownOnCycles ? Color.green : Color.clear, lineWidth: 1.5))
                        .focusable()
                        .focused($crownOnCycles)
                        .digitalCrownRotation($cycles, from: 1, through: 60, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                        .onTapGesture { crownOnCycles = true }
                        .accessibilityLabel(Text(verbatim: tr("\(Int(cycles)) cycles", "\(Int(cycles)) Zyklen")))
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: setCycles(Int(cycles) + 1)
                            case .decrement: setCycles(Int(cycles) - 1)
                            @unknown default: break
                            }
                        }
                    Button { setCycles(Int(cycles) + 1) } label: { Image(systemName: "plus").font(.headline) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .frame(width: 40, height: 40)
                        .disabled(cycles >= 60)
                        .accessibilityLabel(Text(verbatim: tr("One cycle more", "Ein Zyklus mehr")))
                }
                Text(verbatim: tr("cycles · \(TimeCode.short(Double(Int(cycles)) * preset.pattern.cycleDuration))",
                                  "Zyklen · \(TimeCode.short(Double(Int(cycles)) * preset.pattern.cycleDuration))"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    ForEach(Self.quickCycles, id: \.self) { value in
                        Button { setCycles(value) } label: {
                            Text(verbatim: "\(value)")
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(Int(cycles) == value ? Color.green : nil)
                        .accessibilityLabel(Text(verbatim: tr("\(value) cycles", "\(value) Zyklen")))
                    }
                }
                Button {
                    UserDefaults.standard.set(Int(cycles), forKey: key)
                    onStart(Self.spec(for: preset, cycles: Int(cycles)))
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                Text(preset.pattern.summary)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Toggle(isOn: $everyCycle) {
                    Text(verbatim: tr("Voice on every breath", "Stimme bei jedem Atemzug"))
                }
                .font(.footnote)
            }
        }
        .navigationTitle(preset.name)
        .onAppear {
            let saved = UserDefaults.standard.integer(forKey: key)
            cycles = Double(saved > 0 ? saved : preset.pattern.suggestedCycles)
            crownOnCycles = true
        }
    }

    /// Only the breathing itself – no intro, no closing words; a bowl marks the end.
    static func spec(for preset: NamedBreathPattern, cycles: Int) -> PracticeSpec {
        var spec = PracticeSpec.breathing(preset.pattern, name: preset.name, cycles: cycles, quick: true, soundscape: .silence, symbol: preset.symbol)
        spec.segments = spec.segments.filter { $0.kind == .breathe }
        if !spec.segments.isEmpty {
            spec.segments[0].text = ""
            spec.segments[0].bell = BellPlan(atStart: false, atEnd: true)
        }
        return spec
    }
}

struct WatchTimerPicker: View {
    /// The last minutes and interval bell – the timer starts where you left it.
    static let minutesKey = "watch.timer.minutes"
    static let intervalKey = "watch.timer.interval"

    let onStart: (PracticeSpec) -> Void
    @State private var minutes = 10.0
    @State private var interval = 5
    @FocusState private var crownOnMinutes: Bool

    var body: some View {
        // Scrolls on 40 / 41 mm, where the number, the bell and Start don't all fit; the crown stays on the number.
        ScrollView {
            VStack(spacing: 8) {
                Text("\(Int(minutes))")
                    .font(.system(size: 48, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 72)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(crownOnMinutes ? Color.green : Color.clear, lineWidth: 1.5))
                    .focusable()
                    .focused($crownOnMinutes)
                    .digitalCrownRotation($minutes, from: 1, through: 60, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                    .onTapGesture { crownOnMinutes = true }
                Text("minutes · turn the crown (max 60)").font(.caption2).foregroundStyle(.secondary)
                Picker("Bell", selection: $interval) {
                    Text("No interval bell").tag(0)
                    ForEach([1, 2, 5, 10], id: \.self) { Text("Every \($0) min").tag($0) }
                }
                .frame(height: 44)
                Button("Start") {
                    let defaults = UserDefaults.standard
                    defaults.set(Int(minutes), forKey: Self.minutesKey)
                    defaults.set(interval, forKey: Self.intervalKey)
                    onStart(PracticeSpec(
                        id: "timer-\(Int(minutes))",
                        title: String(localized: "Silent Timer"),
                        subtitle: String(localized: "\(Int(minutes)) min"),
                        kind: .timer,
                        segments: [Segment(kind: .timer, title: String(localized: "Sit"), duration: minutes * 60, bell: BellPlan(atStart: true, interval: interval > 0 ? TimeInterval(interval * 60) : nil))],
                        palette: .sand,
                        symbol: "timer"
                    ))
                }
                .buttonStyle(.glassProminent)
            }
        }
        .navigationTitle("Timer")
        .onAppear {
            let defaults = UserDefaults.standard
            let saved = defaults.integer(forKey: Self.minutesKey)
            if (1...60).contains(saved) { minutes = Double(saved) }
            if defaults.object(forKey: Self.intervalKey) != nil {
                let bell = defaults.integer(forKey: Self.intervalKey)
                if [0, 1, 2, 5, 10].contains(bell) { interval = bell }
            }
            crownOnMinutes = true
        }
    }
}

/// Every built-in practice, grouped by kind – straight from the seed, so it works before iCloud has synced.
struct WatchLibraryView: View {
    let onStart: (PracticeSpec) -> Void

    private var groups: [(PracticeKind, [PracticeSpec])] {
        let all = WatchLibrary.builtIns
        return PracticeKind.allCases.compactMap { kind in
            let items = all.filter { $0.kind == kind }
            return items.isEmpty ? nil : (kind, items)
        }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.0) { kind, items in
                Section(kind.pluralTitle) {
                    ForEach(items, id: \.id) { spec in
                        Button { onStart(spec) } label: {
                            HStack {
                                Image(systemName: spec.symbol).foregroundStyle(spec.palette.tint)
                                VStack(alignment: .leading) {
                                    Text(spec.title).lineLimit(2)
                                    Text(TimeCode.minutes(spec.duration)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Library")
    }
}
