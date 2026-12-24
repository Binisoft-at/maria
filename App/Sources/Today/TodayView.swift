import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

/// Today is a "Now" page: one card with the thing that fits this moment (Start right on it), your rituals, four
/// quick starts, your rhythm – then what is planned and what you played lately. Favourites live in the Library.
struct TodayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Practice> { !$0.isArchived }, sort: \Practice.title) private var practices: [Practice]
    @AppStorage(CheckInStore.key) private var lastCheckIn = Data()
    @AppStorage(BuddyPresence.storageKey) private var presenceRaw = BuddyPresence.compact.rawValue
    @State private var suggestionShift = 0
    /// The time the screen was last built for – moves on when the moment of the day or the day itself
    /// changes, so greeting, suggestions and today's minutes don't stay on yesterday after a night in the background.
    @State private var now = TodayClock.now()
    @Namespace private var zoom

    var body: some View {
        let moment = DayMoment(date: now)
        let digest = JournalStats.shared.digest
        let checkIn = CheckInStore.load(from: lastCheckIn)
        let plan = TodayPlanner.plan(app: app, practices: practices, digest: digest, checkIn: checkIn, now: now, shift: suggestionShift)
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.xxl) {
                header(moment, digest: digest)
                if let hero = plan.now {
                    nowCard(hero, plan: plan)
                } else if practices.isEmpty && app.isLibraryReady {
                    EmptyHint(symbol: "sparkles", title: "Your library is empty", message: "Restore the built-in practices or import your own from an AI.", actionTitle: "Restore built-ins") {
                        LibraryService.seedIfNeeded(context, force: true)
                    }
                }
                TodayRituals(day: now, heroIsRoutine: plan.now?.isRoutine == true)
                quickTiles(checkIn: checkIn)
                VStack(alignment: .leading, spacing: Gap.m) {
                    RhythmStrip()
                    MindTodayCard()
                    if showsFocusCycle {
                        FocusCycleCard()
                    }
                }
                upNext
                shelf(String(localized: "Recently played"), subtitle: nil, items: recent)
            }
            .padding(.horizontal, Gap.page)
            .padding(.top, 6)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollRevealedTitle(String(localized: "Today"))
        // A calm page; the moment's colours live in the artwork of the card below.
        .pageBackground()
        .navigationDestination(for: Practice.self) { practice in
            PracticeDetailView(practice: practice)
                .zoomDestination(id: practice.persistentModelID, in: zoom)
        }
        .navigationTitle("Today")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) { CreateMenu() }
            ToolbarItem(placement: .primaryAction) {
                Button { app.openSettings() } label: { Image(systemName: "gearshape") }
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
        let fresh = TodayClock.now()
        if DayMoment(date: fresh) != DayMoment(date: now) || !Calendar.current.isDate(fresh, inSameDayAs: now) {
            now = fresh
            JournalStats.shared.refreshIfNewDay()
        }
    }

    /// The focus cycle has its card while it runs, or when focus and breaks are what you came for.
    private var showsFocusCycle: Bool {
        if app.focus.state != .idle { return true }
        let goals = UserGoal.saved
        return goals.contains(.focus) || goals.contains(.breaks)
    }

    // MARK: Header

    /// Maria's card – the one figure on Today: the date, the moment's greeting and one line. A first visit gets
    /// "Choose a session", a return after a pause "a short moment" – never a word about missed days. Quiet presence
    /// keeps the plain greeting (no figure, no hints).
    @ViewBuilder
    private func header(_ moment: DayMoment, digest: JournalDigest) -> some View {
        let presence = BuddyPresence(rawValue: presenceRaw) ?? .compact
        let state: TodayBuddyState = presence == .quiet ? TodayBuddyState.normal : TodayPlanner.buddyState(digest: digest, hasPractices: !practices.isEmpty, now: now)
        let date = now.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let title = "\(moment.greeting)."
        switch state {
        case .normal:
            BuddyCard(eyebrow: date, title: title, message: moment.invitation, pose: .idle)
        case .firstUse:
            BuddyCard(eyebrow: date, title: title,
                      message: tr("Pick a session that suits you today.", "Wähle eine Sitzung, die heute zu dir passt."),
                      pose: .explaining) {
                Button {
                    app.openLibrary()
                } label: {
                    Text(verbatim: tr("Choose a session", "Sitzung auswählen"))
                }
                .buttonStyle(.primaryAction)
                .accessibilityHint(Text(verbatim: tr("Opens the library", "Öffnet die Bibliothek")))
            }
        case .reentry:
            BuddyCard(eyebrow: date, title: title,
                      message: tr("You can start with a short moment.", "Du kannst mit einem kurzen Moment beginnen."),
                      pose: .explaining) {
                Button {
                    app.play(spec: QuickSpecs.oneMinuteBreath, context: context)
                } label: {
                    Text(verbatim: tr("Breathe for a minute", "Eine Minute atmen"))
                }
                .buttonStyle(.primaryAction)
                .accessibilityHint(Text(verbatim: tr("Starts one minute of breathing", "Startet eine Minute Atmen")))
            }
        }
    }

    // MARK: Now

    @ViewBuilder
    private func nowCard(_ hero: StartAction, plan: TodayPlanner.Plan) -> some View {
        let card: NowCard = {
            if hero.isRoutine, case .routine = hero.target {
                return NowCard(action: hero, secondaryTitle: tr("Edit", "Bearbeiten"), secondarySymbol: "slider.horizontal.3",
                               secondary: { app.sheet = .routineEditor })
            }
            if plan.fromCheckIn {
                return NowCard(action: hero, secondaryTitle: tr("Check in again", "Neu einchecken"), secondarySymbol: "heart.text.square",
                               secondary: { app.sheet = .checkIn }, open: openAction(for: hero))
            }
            if plan.canShuffle {
                return NowCard(action: hero, secondaryTitle: tr("Something else", "Etwas anderes"), secondarySymbol: "arrow.triangle.2.circlepath",
                               secondary: {
                                   withAnimation(Pace.ui) { suggestionShift += 1 }
                                   Haptics.play(.selection)
                               }, open: openAction(for: hero))
            }
            return NowCard(action: hero, open: openAction(for: hero))
        }()
        Group {
            if let practice = hero.practice {
                card
                    .zoomSource(id: practice.persistentModelID, in: zoom)
                    .contextMenu { PracticeContextMenu(practice: practice) }
            } else {
                card
            }
        }
        .id(hero.id)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    /// A practice card opens the practice; everything else starts.
    private func openAction(for hero: StartAction) -> (() -> Void)? {
        guard let practice = hero.practice else { return nil }
        return { app.todayPath.append(practice) }
    }

    // MARK: Quick starts

    private func quickTiles(checkIn: CheckInRecord?) -> some View {
        let recent = checkIn.flatMap { $0.date.timeIntervalSinceNow > -3 * 3600 ? $0 : nil }
        return VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader(title: tr("Quick start", "Schnellstart"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Gap.s), GridItem(.flexible(), spacing: Gap.s)], spacing: Gap.s) {
                QuickTile(title: recent == nil ? tr("Check in", "Einchecken") : tr("Check in again", "Neu einchecken"),
                          detail: recent.map { $0.result.quadrant.title + " · " + $0.date.formatted(date: .omitted, time: .shortened) }
                            ?? tr("Maria picks what may fit", "Maria wählt, was passen könnte"),
                          symbol: "heart.text.square", tint: Palette.ember.middle) {
                    app.sheet = .checkIn
                }
                .contextMenu {
                    Button { app.openAnchors() } label: {
                        Label { Text(verbatim: tr("For hard moments", "Für schwere Momente")) } icon: { Image(systemName: "lifepreserver") }
                    }
                }
                QuickTile(title: tr("Breathe", "Atmen"), detail: tr("1 min · in 5.5, out 5.5", "1 Min. · ein 5,5, aus 5,5"),
                          symbol: "wind", tint: Palette.ocean.middle) {
                    app.play(spec: QuickSpecs.oneMinuteBreath, context: context)
                }
                .contextMenu {
                    Button { app.sheet = .breathe } label: {
                        Label { Text(verbatim: tr("Choose a pattern…", "Muster wählen …")) } icon: { Image(systemName: "slider.horizontal.3") }
                    }
                }
                QuickTile(title: tr("Short break", "Kurze Pause"), detail: tr("Ultra-Rest · 8 min", "Ultra-Rest · 8 Min."),
                          symbol: "cup.and.saucer", tint: Palette.stillwater.middle) {
                    app.startPractice(externalID: "ultra-rest-short", context: context)
                }
                .contextMenu {
                    Button { app.startPractice(externalID: "ultra-rest-long", context: context) } label: {
                        Label { Text(verbatim: tr("Long break · 16 min", "Lange Pause · 16 Min.")) } icon: { Image(systemName: "cup.and.saucer.fill") }
                    }
                    if app.focus.state == .idle {
                        Button {
                            app.focus.start()
                            Haptics.play(.medium)
                        } label: {
                            Label { Text(verbatim: tr("Start a focus block", "Fokusblock starten")) } icon: { Image(systemName: "scope") }
                        }
                    }
                }
                QuickTile(title: tr("Silent timer", "Stiller Timer"), detail: tr("10 min · a bell to begin", "10 Min. · eine Glocke zum Beginn"),
                          symbol: "timer", tint: Palette.sand.top) {
                    app.play(spec: QuickSpecs.silentTimer(minutes: 10), context: context)
                }
                .contextMenu {
                    ForEach([5, 20, 30], id: \.self) { minutes in
                        Button { app.play(spec: QuickSpecs.silentTimer(minutes: minutes), context: context) } label: {
                            Label { Text(verbatim: tr("\(minutes) min", "\(minutes) Min.")) } icon: { Image(systemName: "timer") }
                        }
                    }
                    Button { app.sheet = .timer } label: {
                        Label { Text(verbatim: tr("Other length…", "Andere Länge …")) } icon: { Image(systemName: "slider.horizontal.3") }
                    }
                }
            }
        }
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
            VStack(alignment: .leading, spacing: Gap.m) {
                SectionHeader(title: String(localized: "Up next"), subtitle: String(localized: "Planned and pinned"))
                VStack(spacing: 0) {
                    ForEach(items) { practice in
                        NavigationLink(value: practice) {
                            PracticeRow(practice: practice)
                                .padding(.horizontal, Gap.m)
                                .padding(.vertical, Gap.xs)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { PracticeContextMenu(practice: practice) }
                        if practice.id != items.last?.id {
                            Rectangle()
                                .fill(Tone.divider)
                                .frame(height: 1)
                                .padding(.leading, 86)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .padding(.vertical, 6)
                .surfaceCard(padding: 0)
            }
        }
    }

    @ViewBuilder
    private func shelf(_ title: String, subtitle: String?, items: [Practice]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Gap.m) {
                SectionHeader(title: title, subtitle: subtitle)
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

/// Your rituals on Today: the morning routine as one line (unless it is already the big card), then the prayer
/// and incantation rails. "All" opens the lists on the Rituals tab.
private struct TodayRituals: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    let day: Date
    let heroIsRoutine: Bool

    var body: some View {
        let morning = RoutineStore.shared.morning
        let showsRoutine = !heroIsRoutine && !morning.activeSteps.isEmpty
        let hasPrayers = RoutineStore.shared.prayers.contains { !($0.prayerStep?.prayer.parts.isEmpty ?? true) }
        let hasIncantations = RoutineStore.shared.incantations.contains { RoutineStore.shared.isPlayable($0) }
        if showsRoutine || hasPrayers || hasIncantations {
            VStack(alignment: .leading, spacing: Gap.l) {
                SectionHeader(title: tr("Your rituals", "Deine Rituale"), actionTitle: tr("All", "Alle")) {
                    app.openRituals()
                }
                if showsRoutine {
                    RoutineRow(routine: morning)
                }
                PrayersCard(day: day)
                IncantationsCard(day: day)
            }
        }
    }
}

/// Today's minutes against your goal, the streak and the week – from the shared journal digest (made in the
/// background), so a new entry costs no pass over the whole journal here. Without a streak there is no flame and no
/// "0 days": today's tile says "A minute counts." instead.
private struct RhythmStrip: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Prefs.dailyGoalMinutes) private var goalMinutes = 15

    var body: some View {
        let digest = JournalStats.shared.digest
        let goal = Double(max(1, goalMinutes) * 60)
        let todaySeconds = digest.seconds(on: digest.today)
        let fraction = min(1, todaySeconds / goal)
        let todayMinutes = Int(todaySeconds / 60)
        let weekMinutes = Int(digest.seconds(lastDays: 7) / 60)
        let streak = digest.streak
        // No session today and none yesterday: an invitation instead of a goal to catch up with.
        let restarting = digest.isLoaded && streak == 0 && todaySeconds == 0
        Button {
            app.openJournal()
        } label: {
            HStack(spacing: 0) {
                HStack(spacing: Gap.s) {
                    ZStack {
                        Circle().stroke(Palette.stillwater.middle.opacity(0.18), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(Palette.stillwater.middle, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(Pace.ui, value: fraction)
                        if fraction >= 1 {
                            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Palette.stillwater.middle)
                        }
                    }
                    .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "\(todayMinutes)")
                            .timerFont(24, weight: .semibold)
                            .contentTransition(.numericText(value: Double(todayMinutes)))
                        if restarting {
                            Text(verbatim: tr("A minute counts.", "Eine Minute zählt."))
                                .font(.caption)
                                .foregroundStyle(Tone.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("of \(goalMinutes) min").font(.caption).foregroundStyle(Tone.textSecondary).lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                // While the digest loads, the tile keeps its place (redacted), so a streak doesn't make the strip jump.
                if streak > 0 || !digest.isLoaded {
                    divider
                    rhythmStat("\(streak)", streak == 1 ? String(localized: "day streak") : String(localized: "days streak"), symbol: "flame.fill", tint: .orange)
                }
                divider
                rhythmStat("\(weekMinutes)", String(localized: "min this week"), symbol: "calendar", tint: .teal)
            }
            .padding(.vertical, Gap.m)
            .padding(.horizontal, Gap.xs)
            .foregroundStyle(Tone.textPrimary)
            .redacted(reason: digest.isLoaded ? [] : .placeholder)
            .surfaceCard(padding: 0)
            .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityLabel(accessibilityText(today: todayMinutes, streak: streak, week: weekMinutes, restarting: restarting))
        .accessibilityHint(Text(verbatim: tr("Opens your history", "Öffnet deinen Verlauf")))
    }

    private var divider: some View {
        Rectangle()
            .fill(Tone.divider)
            .frame(width: 1, height: 36)
            .accessibilityHidden(true)
    }

    private func accessibilityText(today: Int, streak: Int, week: Int, restarting: Bool) -> Text {
        if streak > 0 {
            return Text("\(today) of \(goalMinutes) minutes today, \(streak) day streak, \(week) minutes this week")
        }
        if restarting {
            return Text(verbatim: tr("\(today) minutes today. A minute counts. \(week) minutes this week",
                                     "Heute \(today) Minuten. Eine Minute zählt. Diese Woche \(week) Minuten"))
        }
        return Text(verbatim: tr("\(today) of \(goalMinutes) minutes today, \(week) minutes this week",
                                 "Heute \(today) von \(goalMinutes) Minuten, diese Woche \(week) Minuten"))
    }

    private func rhythmStat(_ value: String, _ label: String, symbol: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.caption).foregroundStyle(tint).accessibilityHidden(true)
                Text(verbatim: value).timerFont(22, weight: .semibold)
            }
            Text(verbatim: label).font(.caption).foregroundStyle(Tone.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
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
                Button { app.sheet = .newPractice(.prayer) } label: {
                    Label { Text(verbatim: tr("Guided prayer session", "Geführte Gebetssitzung")) } icon: { Image(systemName: "hands.sparkles") }
                }
                Button { app.sheet = .newSituation } label: { Label("Anchor for a situation", systemImage: "lifepreserver") }
                Button { app.sheet = .newCollection } label: { Label("Collection", systemImage: "square.stack") }
            }
            Section {
                // Your own prayers live in the prayer list on the Rituals tab (read aloud, with positions).
                Button {
                    let prayer = RoutineStore.shared.addPrayer(title: tr("New prayer", "Neues Gebet"))
                    app.openRituals(.prayer(prayer.id))
                } label: {
                    Label { Text(verbatim: tr("Prayer for your list", "Gebet für deine Liste")) } icon: { Image(systemName: "text.badge.plus") }
                }
            } header: {
                Text(verbatim: tr("Rituals", "Rituale"))
            }
            Section("Import") {
                Button { app.sheet = .aiPrompt(nil) } label: { Label("Ask an AI…", systemImage: "sparkles") }
                Button { app.sheet = .importCSV(nil) } label: { Label("Import CSV…", systemImage: "square.and.arrow.down") }
            }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("Create")
    }
}
