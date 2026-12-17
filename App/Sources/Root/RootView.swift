import SwiftUI
import SwiftData
import CoreSpotlight
import MariaCore

extension Notification.Name {
    static let mariaLaunchPractice = Notification.Name("maria.launch.practice")
    static let mariaLaunchRoute = Notification.Name("maria.launch.route")
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Prefs.appearance) private var appearance = "system"
    @AppStorage(Prefs.onboardingDone) private var onboardingDone = false
    @Query private var reminders: [Reminder]
    @Query(filter: #Predicate<Practice> { !$0.isArchived }) private var practices: [Practice]
    /// Start-up (seeding the library) is done: links, Siri and notification taps can find their practice.
    @State private var hasStarted = false

    var body: some View {
        @Bindable var app = app
        content
            .sheet(item: $app.sheet) { route in
                SheetHost(route: route)
                    .environment(app)
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $app.isPlayerPresented) {
                if let player = app.player {
                    PlayerView(player: player).environment(app)
                }
            }
            .fullScreenCover(isPresented: $app.isRoutinePresented, onDismiss: routineDismissed) {
                if let routine = app.routine {
                    RoutineView(model: routine).environment(app)
                }
            }
            #else
            .sheet(isPresented: $app.isPlayerPresented) {
                if let player = app.player {
                    PlayerView(player: player)
                        .environment(app)
                        .frame(minWidth: 760, idealWidth: 860, minHeight: 600, idealHeight: 680)
                }
            }
            .sheet(isPresented: $app.isRoutinePresented, onDismiss: routineDismissed) {
                if let routine = app.routine {
                    RoutineView(model: routine)
                        .environment(app)
                        .frame(minWidth: 760, idealWidth: 860, minHeight: 640, idealHeight: 760)
                }
            }
            #endif
            .overlay(alignment: .bottom) { MiniPlayerPill() }
            .overlay(alignment: .top) { ToastView() }
            .preferredColorScheme(colorScheme)
            .onOpenURL { url in
                // A link that launched the app can arrive before the first start-up: it waits for it.
                if hasStarted {
                    app.handle(url: url, context: context)
                } else {
                    PendingLaunch.url = url
                }
            }
            // Handoff, Siri suggestions and Spotlight (waits for start-up like the intents do).
            .onContinueUserActivity(MariaActivity.practiceType) { MariaActivity.handle($0) }
            .onContinueUserActivity(MariaActivity.routineType) { MariaActivity.handle($0) }
            .onContinueUserActivity(CSSearchableItemActionType) { MariaActivity.handle($0) }
            .task { await startUp() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    app.focus.refresh()
                    app.voice.syncToWatch()
                    LibraryService.deduplicate(context)
                    consumePendingLaunch()
                    prefetchVoices()
                }
            }
            // The practice and title are part of the notification too (changing them must reschedule).
            .onChange(of: reminders.map { "\($0.uuid)\($0.hour)\($0.minute)\($0.weekdaysRaw)\($0.isEnabled)\($0.practiceExternalID)\($0.title)" }) { _, _ in
                rescheduleReminders()
            }
            .onReceive(NotificationCenter.default.publisher(for: .mariaLaunchPractice)) { _ in consumePendingLaunch() }
            .onChange(of: SyncMonitor.shared.importCount) { _, _ in
                // Records just arrived from another device – merge seeded duplicates right away.
                LibraryService.deduplicate(context)
                prefetchVoices()
            }
            .onReceive(NotificationCenter.default.publisher(for: .mariaLaunchRoute)) { _ in consumePendingLaunch() }
            .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in rescheduleRoutineReminder() }
            .modifier(PracticeDeletionDialog())
    }

    /// The summary was closed some other way than "Done": nothing is left running.
    private func routineDismissed() {
        if let routine = app.routine, routine.phase == .finished {
            app.closeRoutine()
        }
    }

    private func rescheduleRoutineReminder() {
        let routine = RoutineStore.shared.morning
        Task { await NotificationService.shared.rescheduleRoutine(routine) }
    }

    @ViewBuilder
    private var content: some View {
        @Bindable var app = app
        #if os(iOS)
        TabView(selection: $app.tab) {
            Tab(MainTab.today.title, systemImage: MainTab.today.symbol, value: MainTab.today) {
                NavigationStack(path: $app.todayPath) { TodayView() }
            }
            Tab(MainTab.library.title, systemImage: MainTab.library.symbol, value: MainTab.library) {
                NavigationStack(path: $app.libraryPath) { LibraryView() }
            }
            Tab(MainTab.anchors.title, systemImage: MainTab.anchors.symbol, value: MainTab.anchors) {
                NavigationStack(path: $app.anchorsPath) { AnchorsView() }
            }
            Tab(MainTab.journal.title, systemImage: MainTab.journal.symbol, value: MainTab.journal) {
                NavigationStack(path: $app.journalPath) { JournalView() }
            }
            Tab(value: MainTab.search, role: .search) {
                NavigationStack(path: $app.searchPath) { SearchView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .fullScreenCover(isPresented: Binding(get: { !onboardingDone }, set: { onboardingDone = !$0 })) {
            OnboardingView { onboardingDone = true }
        }
        #else
        NavigationSplitView {
            MacSidebar()
                .navigationSplitViewColumnWidth(min: 210, ideal: 230)
        } detail: {
            switch app.macSelection ?? .today {
            case .today: NavigationStack(path: $app.todayPath) { TodayView() }
            case .library, .search: NavigationStack(path: $app.libraryPath) { LibraryView() }
            case .anchors: NavigationStack(path: $app.anchorsPath) { AnchorsView() }
            case .journal: NavigationStack(path: $app.journalPath) { JournalView() }
            }
        }
        .sheet(isPresented: Binding(get: { !onboardingDone }, set: { onboardingDone = !$0 })) {
            OnboardingView { onboardingDone = true }
                .frame(width: 620, height: 640)
        }
        #endif
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private func startUp() async {
        LibraryService.seedIfNeeded(context)
        hasStarted = true
        rescheduleReminders()
        rescheduleRoutineReminder()
        SharedSummary.update(context: context)
        consumePendingLaunch()
        #if DEBUG
        await ScreenshotMode.prepare(app: app, context: context)
        #endif
        if app.voice.hasAPIKey {
            await app.voice.refreshAccount()
            // The watch speaks its breathing cues in the same voice (e.g. Dallin) once these clips are there.
            await app.voice.prepareWatchPhrases()
        }
        prefetchVoices()
    }

    /// Practices used anywhere (also on the watch) get their voice on this iPhone for offline use.
    private func prefetchVoices() {
        #if os(iOS)
        Task { await VoicePrefetch.run(app: app, context: context) }
        #endif
    }

    private func rescheduleReminders() {
        let titles = Dictionary(practices.map { ($0.externalID, $0.title) }, uniquingKeysWith: { a, _ in a })
        // Plain values, taken now: the models may be deleted before the task runs.
        let plans = NotificationService.plans(for: reminders, titles: titles)
        Task { await NotificationService.shared.reschedule(plans) }
    }

    private func consumePendingLaunch() {
        guard hasStarted else { return }
        if let url = PendingLaunch.url {
            PendingLaunch.url = nil
            app.handle(url: url, context: context)
        }
        if let id = PendingLaunch.practiceID {
            PendingLaunch.practiceID = nil
            app.startPractice(externalID: id, context: context)
        }
        if let route = PendingLaunch.route, let url = URL(string: "maria://\(route)") {
            PendingLaunch.route = nil
            app.handle(url: url, context: context)
        }
    }
}

#if os(macOS)
struct MacSidebar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \PracticeCollection.sortIndex) private var collections: [PracticeCollection]

    var body: some View {
        @Bindable var app = app
        List(selection: $app.macSelection) {
            Section("Maria") {
                ForEach([MainTab.today, .library, .anchors, .journal], id: \.self) { tab in
                    Label(tab.title, systemImage: tab.symbol).tag(tab)
                }
            }
            if collections.contains(where: { !$0.isHidden }) {
                Section("Collections") {
                    ForEach(collections.filter { !$0.isHidden }) { collection in
                        Button {
                            app.libraryCollectionFilter = collection.name
                            app.macSelection = .library
                        } label: {
                            Label(collection.name, systemImage: collection.symbol)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Section("Create") {
                Button { app.sheet = .checkIn } label: { Label("Check in…", systemImage: "heart.text.square") }.buttonStyle(.plain)
                Button { app.startRoutine(context: context) } label: {
                    Label { Text(verbatim: tr("Morning routine…", "Morgenroutine …")) } icon: { Image(systemName: "sunrise") }
                }
                .buttonStyle(.plain)
                Button { app.sheet = .breathe } label: { Label("Breathe…", systemImage: "wind") }.buttonStyle(.plain)
                Button { app.sheet = .timer } label: { Label("Timer…", systemImage: "timer") }.buttonStyle(.plain)
                Button { app.sheet = .importCSV(nil) } label: { Label("Import from AI…", systemImage: "square.and.arrow.down") }.buttonStyle(.plain)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Maria")
    }
}
#endif

struct SheetHost: View {
    let route: SheetRoute

    var body: some View {
        Group {
            switch route {
            case .newPractice(let kind): PracticeEditorView(practice: nil, initialKind: kind)
            case .editPractice(let practice): PracticeEditorView(practice: practice, initialKind: practice.kind)
            case .importCSV(let text): ImportView(initialText: text, preset: nil)
            case .aiPrompt(let preset): ImportView(initialText: nil, preset: preset)
            case .breathe: BreatheSetupView()
            case .timer: TimerSetupView()
            case .logEntry(let log): LogEditorView(log: log)
            case .settings: SettingsView()
            case .guide: GuideView()
            case .newSituation: SituationEditorView(situation: nil)
            case .editSituation(let situation): SituationEditorView(situation: situation)
            case .newCollection: CollectionEditorView()
            case .checkIn: CheckInView()
            case .checkInPreset(let answers): CheckInView(preset: answers)
            case .routineEditor: RoutineEditorSheet()
            case .prayers: PrayerListSheet()
            case .incantations: IncantationListSheet()
            }
        }
        #if os(macOS)
        .frame(minWidth: 620, idealWidth: 700, minHeight: 560, idealHeight: 720)
        #endif
    }
}

/// Asks before a practice of your own is deleted (it is gone on every device). Built-ins are only hidden.
struct PracticeDeletionDialog: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        let title = app.practicePendingDeletion?.title ?? ""
        return content.confirmationDialog(
            Text(verbatim: tr("Delete “\(title)”?", "„\(title)“ löschen?")),
            isPresented: Binding(get: { app.practicePendingDeletion != nil }, set: { if !$0 { app.practicePendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: app.practicePendingDeletion
        ) { practice in
            Button(tr("Delete", "Löschen"), role: .destructive) {
                app.practicePendingDeletion = nil
                PracticeActions.remove(practice, context: context)
                app.show(tr("Deleted", "Gelöscht"))
            }
        } message: { _ in
            Text(verbatim: tr("It disappears from all your devices – this can’t be undone. Your journal entries stay.",
                              "Sie verschwindet von all deinen Geräten – das lässt sich nicht rückgängig machen. Deine Journal-Einträge bleiben."))
        }
    }
}

/// Floating glass pill for a running session while the full player is hidden.
struct MiniPlayerPill: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        // Also once a minimized session has ended: the completion (mood, note) is one tap away instead of lost.
        if let player = app.player, !app.isPlayerPresented, player.isActive || player.phase == .finished {
            let finished = player.phase == .finished
            HStack(spacing: 12) {
                PracticeArt(seed: player.spec.id, palette: player.spec.palette, motif: player.spec.artMotif)
                    .frame(width: 38, height: 38)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.spec.title).font(.system(.subheadline, design: .serif, weight: .semibold)).lineLimit(1)
                    if finished {
                        Text(verbatim: tr("Finished – tap to reflect", "Fertig – tippen zum Nachspüren"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text("\(player.currentSegment?.title ?? "") · \(TimeCode.clock(player.remaining)) left")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if finished {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(player.spec.palette.tint)
                        .frame(width: 36, height: 36)
                        .accessibilityHidden(true)
                } else {
                    Button { player.togglePlay() } label: {
                        Image(systemName: player.phase == .playing ? "pause.fill" : "play.fill")
                            .font(.headline).frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.phase == .playing ? "Pause" : "Play")
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .padding(.vertical, 7)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, 20)
            #if os(iOS)
            .padding(.bottom, 72)
            #else
            .padding(.bottom, 16)
            .frame(maxWidth: 460)
            #endif
            .onTapGesture { app.isPlayerPresented = true }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

struct ToastView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let toast = app.toast {
            Text(toast)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { app.toast = nil }
        }
    }
}
