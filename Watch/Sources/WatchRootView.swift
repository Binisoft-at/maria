import SwiftUI
import SwiftData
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
    @State private var session: WatchSessionModel?

    var body: some View {
        NavigationStack {
            List {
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
                        WatchBreathePicker { start($0) }
                    } label: {
                        Label("Breathe", systemImage: "wind")
                    }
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
                Section("iCloud") {
                    LabeledContent("Upload", value: SyncMonitor.shared.line(SyncMonitor.shared.lastExport))
                    LabeledContent("Download", value: SyncMonitor.shared.line(SyncMonitor.shared.lastImport))
                    if let error = SyncMonitor.shared.currentProblem {
                        Text(error).font(.caption2).foregroundStyle(.orange)
                    }
                }
                Section {
                    Toggle("Sound", isOn: $soundOn)
                    if soundOn {
                        Toggle("Voice guidance", isOn: $voiceOn)
                        Toggle("Breath chimes", isOn: $chimesOn)
                        Toggle("AirPods", isOn: $headphones)
                    }
                } header: {
                    Text("Sound")
                } footer: {
                    Text(headphones ? "Sessions ask for your AirPods or headphones when they start." : "Voice and singing bowls play on the watch speaker.")
                }
                Section("Settings") {
                    Stepper("Goal \(goal) min", value: $goal, in: 5...120, step: 5)
                    Toggle("Apple Health", isOn: $healthEnabled)
                        .onChange(of: healthEnabled) { _, on in
                            if on { Task { _ = await HealthService.shared.requestAuthorization() } }
                        }
                }
            }
            .navigationTitle("Maria")
            .onChange(of: SyncMonitor.shared.importCount) { _, _ in
                LibraryService.deduplicate(context)
            }
            .fullScreenCover(item: $session) { model in
                WatchSessionView(model: model) { session = nil }
            }
        }
    }

    private var todaySeconds: Double {
        let start = Calendar.current.startOfDay(for: Date())
        return logs.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.durationSeconds }
    }

    private var streak: Int {
        Insights.currentStreak(days: Set(logs.map(\.startedAt)))
    }

    private func startRow(_ title: String, _ subtitle: String, _ symbol: String, _ palette: Palette, spec: @escaping () -> PracticeSpec?) -> some View {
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
        session = WatchSessionModel(spec: spec, practice: practice, context: context)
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
    @State private var minutes = 3.0

    var body: some View {
        List {
            Section {
                Stepper("\(Int(minutes)) min", value: $minutes, in: 1...20, step: 1)
            }
            ForEach(BreathPattern.presets) { preset in
                Button {
                    let p = preset.pattern
                    let duration = max(p.cycleDuration, Double(p.cycles(in: minutes * 60)) * p.cycleDuration)
                    onStart(PracticeSpec(
                        id: "breathe-\(preset.id)",
                        title: preset.name,
                        subtitle: p.summary,
                        kind: .breathing,
                        segments: [Segment(kind: .breathe, title: preset.name, duration: duration, caption: p.summary, breath: p)],
                        palette: .ocean,
                        symbol: preset.symbol
                    ))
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

struct WatchTimerPicker: View {
    let onStart: (PracticeSpec) -> Void
    @State private var minutes = 10.0
    @State private var interval = 5

    var body: some View {
        VStack(spacing: 8) {
            Text("\(Int(minutes))")
                .font(.system(size: 48, weight: .light, design: .rounded))
                .monospacedDigit()
                .focusable()
                .digitalCrownRotation($minutes, from: 1, through: 60, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            Text("minutes · turn the crown (max 60)").font(.caption2).foregroundStyle(.secondary)
            Picker("Bell", selection: $interval) {
                Text("No interval bell").tag(0)
                ForEach([1, 2, 5, 10], id: \.self) { Text("Every \($0) min").tag($0) }
            }
            .frame(height: 44)
            Button("Start") {
                onStart(PracticeSpec(
                    id: "timer-\(Int(minutes))",
                    title: "Silent Timer",
                    subtitle: "\(Int(minutes)) min",
                    kind: .timer,
                    segments: [Segment(kind: .timer, title: "Sit", duration: minutes * 60, bell: BellPlan(atStart: true, interval: interval > 0 ? TimeInterval(interval * 60) : nil))],
                    palette: .sand,
                    symbol: "timer"
                ))
            }
            .buttonStyle(.glassProminent)
        }
        .navigationTitle("Timer")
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
