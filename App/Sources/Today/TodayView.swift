import SwiftUI
import SwiftData
import MariaCore

struct TodayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Practice> { !$0.isArchived }, sort: \Practice.title) private var practices: [Practice]
    @Query(sort: \SessionLog.startedAt, order: .reverse) private var logs: [SessionLog]
    @AppStorage(Prefs.dailyGoalMinutes) private var goalMinutes = 15

    var body: some View {
        let moment = DayMoment()
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                hero(moment: moment)
                QuickActionsGrid()
                FocusCycleCard()
                progressCard
                upNext
                carousel(title: "Favorites", items: practices.filter(\.isFavorite))
                carousel(title: "Recently played", items: Array(practices.filter { $0.lastPlayedAt != nil }.sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }.prefix(8)))
                if practices.isEmpty {
                    EmptyHint(symbol: "sparkles", title: "Your library is empty", message: "Restore the built-in practices or import your own from an AI.", actionTitle: "Restore built-ins") {
                        LibraryService.seedIfNeeded(context, force: true)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .navigationDestination(for: Practice.self) { PracticeDetailView(practice: $0) }
        .navigationTitle("Today")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { CreateMenu() }
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .settings } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
    }

    // MARK: Hero

    private func suggestion(for moment: DayMoment) -> Practice? {
        if app.focus.dueBreakPracticeID != nil, case .breakDue = app.focus.state,
           let id = app.focus.dueBreakPracticeID, let due = practices.first(where: { $0.externalID == id }) {
            return due
        }
        for kind in moment.suggestedKinds {
            let candidates = practices.filter { $0.kind == kind }
            if let favorite = candidates.filter(\.isFavorite).min(by: { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }) {
                return favorite
            }
            if let best = candidates.sorted(by: { ($0.priority, -($0.lastPlayedAt ?? .distantPast).timeIntervalSince1970) > ($1.priority, -($1.lastPlayedAt ?? .distantPast).timeIntervalSince1970) }).first {
                return best
            }
        }
        return practices.first
    }

    @ViewBuilder
    private func hero(moment: DayMoment) -> some View {
        let suggested = suggestion(for: moment)
        let palette = suggested?.palette ?? moment.palette
        ZStack(alignment: .bottomLeading) {
            MariaBackdrop(palette: moment.palette, energy: 0.6)
                .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            VStack(alignment: .leading, spacing: 10) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(moment.palette.secondaryInk)
                Text(moment.greeting)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(moment.palette.ink)
                Text(moment.invitation)
                    .font(.title3)
                    .foregroundStyle(moment.palette.secondaryInk)
                if let suggested {
                    Button {
                        app.play(suggested, context: context)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.fill")
                            VStack(alignment: .leading, spacing: 1) {
                                Text(suggested.title).font(.headline)
                                Text("\(suggested.durationText) · \(suggested.kind.title)").font(.caption).opacity(0.8)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(palette.tint)
                    .padding(.top, 8)
                }
            }
            .padding(24)
        }
        .frame(minHeight: 260)
    }

    // MARK: Progress

    private var todaySeconds: Double {
        let start = Calendar.current.startOfDay(for: Date())
        return logs.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.durationSeconds }
    }

    private var streak: Int {
        Insights.currentStreak(days: Set(logs.map { $0.startedAt }))
    }

    private var weekSeconds: Double {
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        return logs.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.durationSeconds }
    }

    private var progressCard: some View {
        let goal = Double(max(1, goalMinutes) * 60)
        let fraction = min(1, todaySeconds / goal)
        return HStack(spacing: 20) {
            ZStack {
                Circle().stroke(Color.accentColor.opacity(0.15), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(AngularGradient(colors: [Palette.stillwater.middle, Palette.dawn.middle, Palette.stillwater.middle], center: .center), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.8), value: fraction)
                VStack(spacing: 0) {
                    Text("\(Int(todaySeconds / 60))").font(.title2.weight(.bold)).monospacedDigit()
                    Text("of \(goalMinutes)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 10) {
                Text("Mindful minutes today").font(.headline)
                HStack(spacing: 18) {
                    stat(value: "\(streak)", label: streak == 1 ? "day streak" : "day streak", symbol: "flame.fill", tint: .orange)
                    stat(value: "\(Int(weekSeconds / 60))", label: "min this week", symbol: "calendar", tint: .teal)
                }
                Button { app.sheet = .logEntry(nil) } label: {
                    Label("Log a session", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glass)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func stat(value: String, label: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: symbol).foregroundStyle(tint)
                Text(value).font(.title3.weight(.bold)).monospacedDigit()
            }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Up next

    @ViewBuilder
    private var upNext: some View {
        let planned = practices.filter { $0.plannedAt != nil }.sorted { a, b in
            if a.isOverdue != b.isOverdue { return a.isOverdue }
            if a.priority != b.priority { return a.priority > b.priority }
            return (a.plannedAt ?? .distantFuture) < (b.plannedAt ?? .distantFuture)
        }
        let pinned = practices.filter { $0.isPinned && $0.plannedAt == nil }
        if !planned.isEmpty || !pinned.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Up next", subtitle: "Planned and pinned")
                VStack(spacing: 0) {
                    ForEach(planned + pinned) { practice in
                        NavigationLink(value: practice) {
                            PracticeRow(practice: practice)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { PracticeContextMenu(practice: practice) }
                        if practice.id != (planned + pinned).last?.id {
                            Divider().padding(.leading, 82)
                        }
                    }
                }
                .padding(.vertical, 6)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func carousel(title: String, items: [Practice]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: title)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(items) { practice in
                            NavigationLink(value: practice) {
                                PracticeCard(practice: practice, height: 180) {
                                    app.play(practice, context: context)
                                }
                                .frame(width: 240)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { PracticeContextMenu(practice: practice) }
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
            }
        }
    }
}

struct QuickActionsGrid: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context

    private struct Action: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let tint: Color
        let run: () -> Void
    }

    var body: some View {
        let actions: [Action] = [
            Action(id: "breathe", title: "Breathe", symbol: "wind", tint: Palette.ocean.middle) { app.sheet = .breathe },
            Action(id: "timer", title: "Timer", symbol: "timer", tint: Palette.sand.top) { app.sheet = .timer },
            Action(id: "short", title: "Short break", symbol: "cup.and.saucer", tint: Palette.stillwater.middle) { app.startPractice(externalID: "ultra-rest-short", context: context) },
            Action(id: "long", title: "Long break", symbol: "cup.and.saucer.fill", tint: Palette.stillwater.top) { app.startPractice(externalID: "ultra-rest-long", context: context) },
            Action(id: "anchor", title: "I feel…", symbol: "lifepreserver", tint: Palette.ember.middle) {
                app.tab = .anchors
                app.macSelection = .anchors
            },
            Action(id: "ai", title: "Ask an AI", symbol: "sparkles", tint: Palette.lavender.top) { app.sheet = .aiPrompt(nil) },
        ]
        GlassEffectContainer(spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                ForEach(actions) { action in
                    Button(action: action.run) {
                        VStack(spacing: 8) {
                            Image(systemName: action.symbol)
                                .font(.title2)
                                .foregroundStyle(action.tint)
                            Text(action.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 78)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
    }
}

struct CreateMenu: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Menu {
            Section("Start now") {
                Button { app.sheet = .breathe } label: { Label("Breathe", systemImage: "wind") }
                Button { app.sheet = .timer } label: { Label("Silent timer", systemImage: "timer") }
            }
            Section("Create") {
                Button { app.sheet = .newPractice(.meditation) } label: { Label("Guided session", systemImage: "waveform") }
                Button { app.sheet = .newPractice(.breakProtocol) } label: { Label("Break protocol", systemImage: "cup.and.saucer") }
                Button { app.sheet = .newPractice(.breathing) } label: { Label("Breathing practice", systemImage: "wind") }
                Button { app.sheet = .newPractice(.prayer) } label: { Label("Prayer", systemImage: "hands.sparkles") }
                Button { app.sheet = .newSituation } label: { Label("Anchor for a situation", systemImage: "lifepreserver") }
                Button { app.sheet = .newCollection } label: { Label("Collection", systemImage: "square.stack") }
            }
            Section("Import") {
                Button { app.sheet = .aiPrompt(nil) } label: { Label("Ask an AI…", systemImage: "sparkles") }
                Button { app.sheet = .importCSV(nil) } label: { Label("Import CSV…", systemImage: "square.and.arrow.down") }
                Button { app.sheet = .logEntry(nil) } label: { Label("Log a session", systemImage: "square.and.pencil") }
            }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("Create")
    }
}
