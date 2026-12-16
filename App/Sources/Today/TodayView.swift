import SwiftUI
import SwiftData
import MariaCore

struct TodayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Practice> { !$0.isArchived }, sort: \Practice.title) private var practices: [Practice]
    @State private var suggestionShift = 0
    /// The time the screen was last built for – moves on when the moment of the day or the day itself
    /// changes, so greeting, suggestions and today's minutes don't stay on yesterday after a night in the background.
    @State private var now = Date()
    @Namespace private var zoom

    var body: some View {
        let moment = DayMoment(date: now)
        let suggestions = rankedSuggestions(for: moment)
        ScrollView {
            // Four movements, each tight inside and with air between them: your rituals, this moment,
            // your rhythm, your library.
            VStack(alignment: .leading, spacing: 40) {
                header(moment)
                VStack(alignment: .leading, spacing: 22) {
                    RoutineCard()
                    PrayersCard(day: now)
                    IncantationsCard(day: now)
                }
                VStack(alignment: .leading, spacing: 18) {
                    CheckInCard()
                    if !suggestions.isEmpty {
                        heroCard(suggestions[suggestionShift % suggestions.count], canShuffle: suggestions.count > 1)
                    }
                    quickStarts
                }
                VStack(alignment: .leading, spacing: 14) {
                    RhythmStrip(today: Calendar.current.startOfDay(for: now))
                    FocusCycleCard()
                }
                VStack(alignment: .leading, spacing: 32) {
                    upNext
                    shelf(String(localized: "Favorites"), subtitle: String(localized: "The ones you come back to"), items: practices.filter(\.isFavorite))
                    shelf(String(localized: "Recently played"), subtitle: nil, items: recent)
                    if practices.isEmpty {
                        EmptyHint(symbol: "sparkles", title: "Your library is empty", message: "Restore the built-in practices or import your own from an AI.", actionTitle: "Restore built-ins") {
                            LibraryService.seedIfNeeded(context, force: true)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollRevealedTitle(String(localized: "Today"))
        .background(alignment: .top) { AmbientAura(palette: moment.palette) }
        .navigationDestination(for: Practice.self) { practice in
            PracticeDetailView(practice: practice)
                .zoomDestination(id: practice.persistentModelID, in: zoom)
        }
        .navigationTitle("Today")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) { CreateMenu() }
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .settings } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshClock() }
        }
        .task {
            // Checked once a minute while Today is on screen; the view only updates when something changed.
            while !Task.isCancelled {
                refreshClock()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    private func refreshClock() {
        let fresh = Date()
        if DayMoment(date: fresh) != DayMoment(date: now) || !Calendar.current.isDate(fresh, inSameDayAs: now) {
            now = fresh
        }
    }

    // MARK: Header

    private func header(_ moment: DayMoment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .eyebrowStyle()
                .foregroundStyle(.secondary)
            Text("\(moment.greeting).")
                .font(.display(36))
            Text(moment.invitation)
                .font(.display(24, weight: .regular))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: Suggestion

    /// Best practices for this moment: a due break first, then the moment's kinds and your goals,
    /// favourites and priority up, things you already did today down.
    private func rankedSuggestions(for moment: DayMoment) -> [Practice] {
        if case .breakDue = app.focus.state, let id = app.focus.dueBreakPracticeID,
           let due = practices.first(where: { $0.externalID == id }) {
            return [due] + practices.filter { $0.kind == .breakProtocol && $0 !== due }
        }
        let goalKinds = Set(UserGoal.saved.flatMap(\.kinds))
        let today = Calendar.current.startOfDay(for: now)
        func score(_ p: Practice) -> Double {
            var s = 0.0
            if let index = moment.suggestedKinds.firstIndex(of: p.kind) { s += Double(4 - min(index, 3)) * 1.5 }
            if goalKinds.contains(p.kind) { s += 2 }
            if p.isFavorite { s += 1.5 }
            s += Double(p.priority) * 0.5
            if let last = p.lastPlayedAt, last >= today { s -= 3 }
            return s
        }
        // Each practice scored once (not twice per comparison while sorting).
        var ranked: [(practice: Practice, score: Double)] = []
        for practice in practices {
            let value = score(practice)
            if value > 0 { ranked.append((practice: practice, score: value)) }
        }
        ranked.sort { (a: (practice: Practice, score: Double), b: (practice: Practice, score: Double)) -> Bool in
            if a.score != b.score { return a.score > b.score }
            return a.practice.title < b.practice.title
        }
        return ranked.prefix(6).map { $0.practice }
    }

    private func heroCard(_ practice: Practice, canShuffle: Bool) -> some View {
        ArtCard(practice: practice, size: .hero) {
            HStack(spacing: 12) {
                Button {
                    app.play(practice, context: context)
                } label: {
                    Label("Begin", systemImage: "play.fill")
                        .font(.headline)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(practice.palette.middle)
                Text(practice.durationText)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .opacity(0.9)
                Spacer(minLength: 8)
                if canShuffle {
                    Button {
                        withAnimation(.snappy) { suggestionShift += 1 }
                        Haptics.play(.selection)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .circle)
                    .accessibilityLabel("Something else")
                }
            }
            .padding(.top, 18)
        }
        .zoomSource(id: practice.persistentModelID, in: zoom)
        .onTapGesture { app.todayPath.append(practice) }
        .contextMenu { PracticeContextMenu(practice: practice) }
        .id(practice.persistentModelID)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    // MARK: Quick starts

    private var quickStarts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    QuickPill(title: "Breathe · 1 min", symbol: "wind", tint: Palette.ocean.middle) {
                        app.play(spec: QuickSpecs.oneMinuteBreath, context: context)
                    }
                    QuickPill(title: "Short break", symbol: "cup.and.saucer", tint: Palette.stillwater.middle) {
                        app.startPractice(externalID: "ultra-rest-short", context: context)
                    }
                    QuickPill(title: "Long break", symbol: "cup.and.saucer.fill", tint: Palette.stillwater.top) {
                        app.startPractice(externalID: "ultra-rest-long", context: context)
                    }
                    QuickPill(title: "Silent · 10 min", symbol: "timer", tint: Palette.sand.top) {
                        app.play(spec: QuickSpecs.silentTimer(minutes: 10), context: context)
                    }
                    QuickPill(title: "I feel…", symbol: "lifepreserver", tint: Palette.ember.middle) {
                        app.tab = .anchors
                        app.macSelection = .anchors
                    }
                    QuickPill(title: "More…", symbol: "slider.horizontal.3", tint: Palette.lavender.top) {
                        app.sheet = .breathe
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .scrollClipDisabled()
    }

    // MARK: Up next & shelves

    private var recent: [Practice] {
        Array(practices.filter { $0.lastPlayedAt != nil }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
            .prefix(8))
    }

    @ViewBuilder
    private var upNext: some View {
        let planned = practices.filter { $0.plannedAt != nil }.sorted { a, b in
            if a.isOverdue != b.isOverdue { return a.isOverdue }
            if a.priority != b.priority { return a.priority > b.priority }
            return (a.plannedAt ?? .distantFuture) < (b.plannedAt ?? .distantFuture)
        }
        let pinned = practices.filter { $0.isPinned && $0.plannedAt == nil }
        let items = planned + pinned
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ShelfHeader(title: String(localized: "Up next"), subtitle: String(localized: "Planned and pinned"))
                VStack(spacing: 0) {
                    ForEach(items) { practice in
                        NavigationLink(value: practice) {
                            PracticeRow(practice: practice)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { PracticeContextMenu(practice: practice) }
                        if practice.id != items.last?.id {
                            Divider().padding(.leading, 84)
                        }
                    }
                }
                .padding(.vertical, 6)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func shelf(_ title: String, subtitle: String?, items: [Practice]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ShelfHeader(title: title, subtitle: subtitle)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(items) { practice in
                            NavigationLink(value: practice) {
                                ArtCard(practice: practice, size: .regular)
                                    .frame(width: 210)
                                    .zoomSource(id: practice.persistentModelID, in: zoom)
                            }
                            .buttonStyle(PressableCardStyle())
                            .contextMenu { PracticeContextMenu(practice: practice) }
                            .shelfScrollTransition()
                        }
                    }
                    .padding(.vertical, 10)
                }
                .scrollClipDisabled()
            }
        }
    }
}

/// Today's minutes, the streak and the week. Its own view with its own query: a new journal entry
/// updates only this strip, and the logs are walked once per update (not once per number).
private struct RhythmStrip: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \SessionLog.startedAt, order: .reverse) private var logs: [SessionLog]
    @AppStorage(Prefs.dailyGoalMinutes) private var goalMinutes = 15
    /// Midnight of the day on screen.
    let today: Date

    private struct Stats {
        var todaySeconds: Double = 0
        var weekSeconds: Double = 0
        var streak = 0
    }

    private func makeStats() -> Stats {
        let calendar = Calendar.current
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        var result = Stats()
        var days = Set<Date>()
        for log in logs {
            let start = log.startedAt
            days.insert(calendar.startOfDay(for: start))
            guard start < tomorrow else { continue }
            if start >= weekStart { result.weekSeconds += log.durationSeconds }
            if start >= today { result.todaySeconds += log.durationSeconds }
        }
        result.streak = Insights.currentStreak(days: days, today: today, calendar: calendar)
        return result
    }

    var body: some View {
        let stats = makeStats()
        let goal = Double(max(1, goalMinutes) * 60)
        let fraction = min(1, stats.todaySeconds / goal)
        let todayMinutes = Int(stats.todaySeconds / 60)
        let weekMinutes = Int(stats.weekSeconds / 60)
        let streak = stats.streak
        Button {
            app.tab = .journal
            app.macSelection = .journal
        } label: {
            HStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(Palette.stillwater.middle.opacity(0.18), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(Palette.stillwater.middle, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.spring(duration: 0.8), value: fraction)
                        if fraction >= 1 {
                            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Palette.stillwater.middle)
                        }
                    }
                    .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(todayMinutes)").font(.timer(24, weight: .semibold))
                        Text("of \(goalMinutes) min").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
                Divider().frame(height: 36)
                rhythmStat("\(streak)", streak == 1 ? String(localized: "day streak") : String(localized: "days streak"), symbol: "flame.fill", tint: .orange)
                Divider().frame(height: 36)
                rhythmStat("\(weekMinutes)", String(localized: "min this week"), symbol: "calendar", tint: .teal)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 8)
            .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityLabel("\(todayMinutes) of \(goalMinutes) minutes today, \(streak) day streak, \(weekMinutes) minutes this week")
    }

    private func rhythmStat(_ value: String, _ label: String, symbol: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.caption).foregroundStyle(tint)
                Text(value).font(.timer(22, weight: .semibold))
            }
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Ready-made specs for one-tap quick starts.
enum QuickSpecs {
    static var oneMinuteBreath: PracticeSpec {
        PracticeSpec(
            id: "quick-breath-1",
            title: String(localized: "One Minute of Breath"),
            subtitle: String(localized: "1 min · in 5.5 · out 5.5"),
            kind: .breathing,
            segments: [
                Segment(kind: .breathe, title: String(localized: "Breathe"), duration: 55, text: String(localized: "Just follow the circle."), caption: String(localized: "In 5.5 · out 5.5"), breath: .coherent),
                Segment(kind: .rest, title: String(localized: "Settle"), duration: 5),
            ],
            style: .calm,
            soundscape: .ocean,
            palette: .ocean,
            symbol: "wind"
        )
    }

    static func silentTimer(minutes: Int) -> PracticeSpec {
        PracticeSpec(
            id: "timer-\(minutes)",
            title: String(localized: "Silent Timer"),
            subtitle: String(localized: "\(minutes) min"),
            kind: .timer,
            segments: [Segment(kind: .timer, title: String(localized: "Silent sitting"), duration: TimeInterval(minutes * 60), caption: String(localized: "Just sit. Return when you notice you’ve left."), bell: BellPlan(atStart: true))],
            style: .meditative,
            soundscape: .silence,
            palette: .sand,
            symbol: "timer"
        )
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
