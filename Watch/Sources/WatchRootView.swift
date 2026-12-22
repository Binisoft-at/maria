import SwiftUI
import SwiftData
import WatchKit
import MariaCore

/// The pages of the home screen, top to bottom – the crown goes from one to the next.
enum WatchHomePage: String, Hashable {
    /// What fits right now: the morning routine, a prayer at its usual time, breathing – or "all done".
    case now
    /// The favorite breathing, one tap to start.
    case breathe
    /// Prayers and incantations (only when there are some).
    case prayers
    /// Breaks, timer, library, favorites, logging.
    case practices
    /// The ring, the streaks and the last sessions.
    case today
}

/// Screens the home screen pushes.
enum WatchRoute: Hashable {
    case settings
    /// The breathing setup for a preset (its id).
    case setup(String)
    case breathePicker
    case timer
    case library
    case log
    /// Why an incantation can't play yet (its id).
    case incantationHelp(String)
    /// Theater Mode and the routine: a Shortcut switches it off and starts the run.
    case theaterHelp
}

struct WatchRootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Practice> { $0.isFavorite && !$0.isArchived }, sort: \Practice.title) private var favorites: [Practice]
    /// The journal of the last 400 days – every streak the watch shows fits in it, without loading years of entries.
    @Query private var logs: [SessionLog]
    @AppStorage("watch.goal") private var goal = 15
    @AppStorage(WatchSound.enabledKey) private var soundOn = true
    @State private var session: WatchSessionModel?
    @State private var routineRun: WatchRoutineModel?
    @State private var homePage: WatchHomePage
    @State private var path: [WatchRoute]
    /// Everything the home screen shows from the journal, worked out in one pass when the journal changes – not on
    /// every render.
    @State private var snapshot: WatchHomeSnapshot?
    /// Bumped when a routine or a recording arrived from the iPhone – an incantation may be playable now.
    @State private var routineTick = 0
    /// Bumped to scroll the prayers page to the incantations (maria://incantations).
    @State private var incantationFocus = 0

    init(startPage: WatchHomePage = .now, startRoute: WatchRoute? = nil) {
        // Whole days, so the query stays the same between renders of the same day.
        let cutoff = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-400 * 86_400)
        _logs = Query(filter: #Predicate<SessionLog> { $0.startedAt >= cutoff }, sort: \SessionLog.startedAt, order: .reverse)
        _homePage = State(initialValue: startPage)
        _path = State(initialValue: startRoute.map { [$0] } ?? [])
    }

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
        .onAppear {
            if snapshot == nil { refreshSnapshot() }
            consumeLaunch()
        }
        // A notification, Siri, a shortcut or the Action button asked for something (it may also have launched the app).
        .onReceive(NotificationCenter.default.publisher(for: .mariaWatchLaunch)) { _ in consumeLaunch() }
        // A complication: maria://routine, maria://breathe, maria://prayers, maria://incantations, maria://home.
        .onOpenURL { url in
            guard let request = WatchLaunch.request(for: url) else { return }
            WatchLaunch.pending = request
            consumeLaunch()
        }
        .onChange(of: logs) { _, _ in refreshSnapshot() }
        .onChange(of: scenePhase) { _, phase in
            // A new day may have begun while the app was in the background.
            if phase == .active { refreshSnapshot() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mariaWatchLibraryReady)) { _ in refreshSnapshot() }
        .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in routineTick += 1 }
        .onChange(of: SyncMonitor.shared.importCount) { _, _ in
            LibraryService.deduplicate(context)
        }
    }

    // MARK: Home

    private var home: some View {
        let snap = snapshot ?? WatchHomeSnapshot()
        let pick = self.pick(snap)
        let hasPrayers = !prayers.isEmpty || !incantations.isEmpty
        let preset = snap.favoriteBreathing
        return NavigationStack(path: $path) {
            TabView(selection: $homePage) {
                WatchNowCard(pick: pick, snapshot: snap, goal: goal, isFront: homePage == .now && path.isEmpty,
                             start: { start(pick) }, breatheShort: { startShortBreathing() })
                    .tag(WatchHomePage.now)
                    .containerBackground(WatchHues.gradient(pick.hues), for: .tabView)
                WatchBreatheCard(preset: preset, minutes: WatchBreatheSetup.savedMinutes(for: preset),
                                 streak: snap.breathingStreak, isFront: homePage == .breathe && path.isEmpty,
                                 start: { startFavoriteBreathing() },
                                 adjust: { path.append(.setup(preset.id)) },
                                 others: { path.append(.breathePicker) })
                    .tag(WatchHomePage.breathe)
                    .containerBackground(WatchHues.gradient(WatchHues.palette(.ocean)), for: .tabView)
                if hasPrayers {
                    WatchPrayersPage(prayers: prayers, incantations: incantations, snapshot: snap, hour: currentHour,
                                     soundOn: soundOn, focus: incantationFocus,
                                     start: { startRoutine($0, autoBegin: true) },
                                     help: { path.append(.incantationHelp($0.id)) })
                        .id(routineTick)
                        .tag(WatchHomePage.prayers)
                        .containerBackground(Tone.background.gradient, for: .tabView)
                }
                WatchPracticesPage(favorites: favorites, startBuiltIn: { startBuiltIn($0) }, start: { start($0.spec, practice: $0) })
                    .tag(WatchHomePage.practices)
                    .containerBackground(Tone.background.gradient, for: .tabView)
                // The list pages sit on the calm background of buddy design v1.0; Now and Breathe keep their colours
                // (the watch's practice artwork).
                WatchTodayPage(snapshot: snap, goal: goal, recent: Array(logs.prefix(5)),
                               breathe: { withAnimation(Pace.ui) { homePage = .breathe } })
                    .tag(WatchHomePage.today)
                    .containerBackground(Tone.background.gradient, for: .tabView)
            }
            .tabViewStyle(.verticalPage)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // Today's ring – one tap goes to the Today page.
                    Button {
                        withAnimation(Pace.ui) { homePage = .today }
                    } label: {
                        GoalRing(fraction: snap.goalFraction(goal), lineWidth: 3.5) { EmptyView() }
                            .frame(width: 22, height: 22)
                    }
                    .accessibilityLabel(Text(verbatim: tr("Today: \(Int(snap.todaySeconds / 60)) of \(goal) minutes",
                                                          "Heute: \(Int(snap.todaySeconds / 60)) von \(goal) Minuten")))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: WatchRoute.settings) {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel(Text(verbatim: tr("Settings", "Einstellungen")))
                }
            }
            .navigationDestination(for: WatchRoute.self) { route in
                destination(route)
            }
        }
        .onChange(of: hasPrayers) { _, has in
            // The page went away (the lists were emptied on the iPhone).
            if !has && homePage == .prayers { homePage = .now }
        }
    }

    @ViewBuilder
    private func destination(_ route: WatchRoute) -> some View {
        switch route {
        case .settings:
            WatchSettingsView()
        case .setup(let id):
            WatchBreatheSetup(preset: BreathPattern.presets.first { $0.id == id } ?? BreathPattern.presets[0]) { startBreathing($0) }
        case .breathePicker:
            WatchBreathePicker()
        case .timer:
            WatchTimerPicker { start($0) }
        case .library:
            WatchLibraryView { spec in
                start(spec, practice: LibraryService.practice(externalID: spec.id, in: context))
            }
        case .log:
            WatchQuickLogView()
        case .incantationHelp(let id):
            if let incantation = RoutineStore.shared.routine(id) {
                WatchIncantationHelp(incantation: incantation, soundOn: soundOn)
            } else {
                Text(verbatim: tr("This incantation is gone.", "Diese Incantation gibt es nicht mehr."))
            }
        case .theaterHelp:
            WatchTheaterHelp()
        }
    }

    private var morning: Routine { RoutineStore.shared.morning }

    private var prayers: [Routine] {
        RoutineStore.shared.prayers.filter { !($0.prayerStep?.prayer.parts.isEmpty ?? true) }
    }

    private var incantations: [Routine] {
        RoutineStore.shared.incantations.filter { !($0.audioStep?.affirmations.isEmpty ?? true) }
    }

    /// The hour of the day as a fraction (7:30 = 7.5). Screenshot runs can set it with `-MariaHour`.
    private var currentHour: Double {
        #if DEBUG
        if UserDefaults.standard.object(forKey: "MariaHour") != nil {
            return UserDefaults.standard.double(forKey: "MariaHour")
        }
        #endif
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
    }

    /// What the Now page offers: the morning routine in the morning, a prayer or incantation around the time you
    /// usually do it (learned from the journal), breathing – or "all done" once today's goal is met.
    private func pick(_ snap: WatchHomeSnapshot) -> WatchPick {
        let hour = currentHour
        if !morning.activeSteps.isEmpty, !snap.doneToday.contains(morning.logID), hour >= 4, hour < 12 {
            return .routine(morning)
        }
        var best: (pick: WatchPick, distance: Double)?
        func consider(_ candidate: WatchPick, _ routine: Routine) {
            guard !snap.doneToday.contains(routine.logID), let usual = snap.usualHour[routine.logID] else { return }
            let gap = abs(hour - usual)
            let distance = min(gap, 24 - gap)
            guard distance <= 1.5 else { return }
            if best == nil || distance < best!.distance { best = (candidate, distance) }
        }
        for prayer in prayers { consider(.prayer(prayer), prayer) }
        for incantation in incantations where soundOn && RoutineStore.shared.isPlayable(incantation) {
            consider(.incantation(incantation), incantation)
        }
        if let best { return best.pick }
        return snap.todaySeconds >= Double(goal * 60) ? .allDone : .breathe(snap.favoriteBreathing)
    }

    private func refreshSnapshot() {
        snapshot = WatchHomeSnapshot(logs: logs, morningLogID: morning.logID)
    }

    // MARK: Starting runs

    /// Every run starts here: the pulse permission is asked once, in context – right before the first run, not at
    /// launch – then the run replaces the home screen.
    private func launch(_ open: @escaping @MainActor () -> Void) {
        guard session == nil, routineRun == nil else { return }
        Task { @MainActor in
            await HeartRateMonitor.requestAuthorizationIfNeeded()
            guard session == nil, routineRun == nil else { return }
            path = []
            open()
        }
    }

    private func start(_ pick: WatchPick) {
        switch pick {
        case .routine: startRoutine()
        case .prayer(let routine), .incantation(let routine): startRoutine(routine, autoBegin: true)
        case .breathe: startFavoriteBreathing()
        case .allDone: startShortBreathing()
        }
    }

    /// The morning routine – or a prayer or incantation of your lists (those start right away: you just chose one).
    private func startRoutine(_ chosen: Routine? = nil, autoBegin: Bool = false) {
        let routine = RoutineStore.shared.resolved(chosen ?? RoutineStore.shared.morning)
        guard !routine.activeSteps.isEmpty else { return }
        let context = self.context
        launch { routineRun = WatchRoutineModel(routine: routine, context: context, autoBegin: autoBegin) }
    }

    /// Breathing from the watch: 3-second countdown, then straight into the first inhale.
    private func startBreathing(_ spec: PracticeSpec) {
        let context = self.context
        launch {
            session = WatchSessionModel(spec: spec, practice: nil, context: context, countdown: 3, cueCycles: WatchBreatheSetup.cueCycles)
        }
    }

    /// The favorite breathing for the minutes chosen last.
    private func startFavoriteBreathing() {
        let preset = (snapshot ?? WatchHomeSnapshot()).favoriteBreathing
        let minutes = WatchBreatheSetup.savedMinutes(for: preset)
        startBreathing(WatchBreatheSetup.spec(for: preset, cycles: WatchBreatheSetup.cycles(for: preset, minutes: minutes)))
    }

    /// "All done" – a short breather anyway: 3 minutes of the favorite.
    private func startShortBreathing() {
        let preset = (snapshot ?? WatchHomeSnapshot()).favoriteBreathing
        startBreathing(WatchBreatheSetup.spec(for: preset, cycles: WatchBreatheSetup.cycles(for: preset, minutes: 3)))
    }

    private func startBuiltIn(_ id: String) {
        guard let spec = WatchLibrary.builtIn(id) else { return }
        start(spec, practice: LibraryService.practice(externalID: spec.id, in: context))
    }

    private func start(_ spec: PracticeSpec, practice: Practice? = nil) {
        // Quick mode and own cycles chosen on the iPhone apply here too.
        let chosen = spec.hasBreathing ? spec.applying(WatchBridge.breathingOptions(for: spec.id)) : spec
        let context = self.context
        launch {
            session = WatchSessionModel(spec: chosen, practice: practice, context: context, cueCycles: WatchBreatheSetup.cueCycles)
        }
    }

    /// The same session once more from its summary – same practice, cycles, countdown and spoken cues.
    private func again(_ finished: WatchSessionModel) {
        session = WatchSessionModel(spec: finished.spec, practice: finished.practice, context: context,
                                    countdown: finished.countdownSeconds, cueCycles: finished.cueCycles)
    }

    /// Handles what a notification, an intent or a complication asked for. A run in progress is never replaced.
    private func consumeLaunch() {
        guard let request = WatchLaunch.pending else { return }
        WatchLaunch.pending = nil
        guard session == nil, routineRun == nil else { return }
        let snap = snapshot ?? WatchHomeSnapshot(logs: logs, morningLogID: morning.logID)
        switch request {
        case .routine(let force):
            // From a complication: done today (or nothing to do) – just show home.
            if !force && (snap.doneToday.contains(morning.logID) || morning.activeSteps.isEmpty) {
                path = []
                homePage = .now
                return
            }
            startRoutine()
        case .routineID(let id):
            guard let routine = RoutineStore.shared.routine(id) else {
                path = []
                homePage = prayers.isEmpty && incantations.isEmpty ? .now : .prayers
                return
            }
            if routine.isIncantation && !(soundOn && RoutineStore.shared.isPlayable(routine)) {
                homePage = .prayers
                path = [.incantationHelp(id)]
                return
            }
            startRoutine(routine, autoBegin: routine.id != morning.id)
        case .practice(let id):
            let practice = LibraryService.practice(externalID: id, in: context)
            guard let spec = practice?.spec ?? WatchLibrary.builtIn(id) else { return }
            start(spec, practice: practice)
        case .breathe(let startNow):
            if startNow {
                startFavoriteBreathing()
            } else {
                homePage = .breathe
                path = [.setup(snap.favoriteBreathing.id)]
            }
        case .page(let page):
            path = []
            homePage = page == .prayers && prayers.isEmpty && incantations.isEmpty ? .now : page
        case .incantations:
            path = []
            guard !(prayers.isEmpty && incantations.isEmpty) else {
                homePage = .now
                return
            }
            homePage = .prayers
            incantationFocus += 1
        }
    }
}

// MARK: - What the home screen knows from the journal

/// One pass over the (bounded) journal: done today, usual times, today's minutes, the streaks and the favorite
/// breathing. Rebuilt when the journal changes, the app comes back or the built-in library is ready.
struct WatchHomeSnapshot {
    /// Ids (`practiceExternalID`) completed today.
    var doneToday: Set<String> = []
    /// The usual start hour per id (median of the last 30 days, at least 2 runs).
    var usualHour: [String: Double] = [:]
    var todaySeconds = 0.0
    var streak = 0
    var breathingStreak = 0
    var routineStreak = 0
    /// The breathing used most in the last 14 days (iPhone and watch), Coherent until there is one.
    var favoriteBreathing = BreathPattern.presets[0]

    init() {}

    init(logs: [SessionLog], morningLogID: String, now: Date = Date()) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let monthAgo = now.addingTimeInterval(-30 * 86_400)
        let fortnightAgo = now.addingTimeInterval(-15 * 86_400)
        let breathing = PracticeKind.breathing.rawValue
        // Parsing the seed must never block the home screen: until the library is loaded, only quick breathing
        // ("breathe-…") counts for the favorite – the snapshot is rebuilt once it is there.
        let library = WatchLibrary.loaded
        var days = Set<Date>()
        var breathingDays = Set<Date>()
        var routineDays = Set<Date>()
        var hours: [String: [Double]] = [:]
        var uses: [BreathingFavorite.Use] = []
        for log in logs {
            let start = log.startedAt
            let id = log.practiceExternalID
            days.insert(start)
            if start >= today { todaySeconds += log.durationSeconds }
            if log.kindRaw == breathing { breathingDays.insert(start) }
            if log.completed && !id.isEmpty {
                if start >= today { doneToday.insert(id) }
                if id == morningLogID { routineDays.insert(start) }
                if start >= monthAgo {
                    let parts = calendar.dateComponents([.hour, .minute], from: start)
                    hours[id, default: []].append(Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60)
                }
            }
            if start >= fortnightAgo, !id.isEmpty {
                let pattern: BreathPattern?
                if id.hasPrefix("breathe-") {
                    pattern = BreathingFavorite.pattern(forPracticeID: id, library: [])
                } else if let library {
                    pattern = BreathingFavorite.pattern(forPracticeID: id, library: library)
                } else {
                    pattern = nil
                }
                if let pattern { uses.append(BreathingFavorite.Use(pattern: pattern, date: start)) }
            }
        }
        streak = Insights.currentStreak(days: days, today: now)
        breathingStreak = Insights.currentStreak(days: breathingDays, today: now)
        routineStreak = Insights.currentStreak(days: routineDays, today: now)
        for (id, values) in hours where values.count >= 2 {
            usualHour[id] = Self.median(values)
        }
        favoriteBreathing = BreathingFavorite.favorite(from: uses, now: now) ?? BreathPattern.presets[0]
    }

    func goalFraction(_ goalMinutes: Int) -> Double {
        min(1, todaySeconds / Double(max(1, goalMinutes) * 60))
    }

    /// The median hour – around midnight the times wrap (23:30 and 0:30 are close), so the values are first turned
    /// to lie within 12 hours of the first one.
    private static func median(_ values: [Double]) -> Double {
        guard let first = values.first else { return 0 }
        let unwrapped = values.map { value -> Double in
            if value - first > 12 { return value - 24 }
            if first - value > 12 { return value + 24 }
            return value
        }.sorted()
        let middle = unwrapped.count / 2
        let median = unwrapped.count % 2 == 0 ? (unwrapped[middle - 1] + unwrapped[middle]) / 2 : unwrapped[middle]
        return (median + 24).truncatingRemainder(dividingBy: 24)
    }
}

/// What the Now page offers.
enum WatchPick {
    case routine(Routine)
    case prayer(Routine)
    case incantation(Routine)
    case breathe(NamedBreathPattern)
    case allDone

    /// The page's background – the same colours as the run it starts.
    var hues: [Color] {
        switch self {
        case .routine: return WatchHues.sunrise
        case .prayer: return WatchHues.prayer
        case .incantation: return WatchHues.incantation
        case .breathe: return WatchHues.palette(.ocean)
        case .allDone: return WatchHues.palette(.stillwater)
        }
    }
}
