import SwiftUI
import SwiftData
import CoreSpotlight
import MariaCore
import BinisoftKit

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
    /// Start-up (seeding the library) is done: links, Siri and notification taps can find their practice.
    @State private var hasStarted = false
    /// Records from iCloud come in bursts: one merge after the burst instead of one per batch.
    @State private var mergeTask: Task<Void, Never>?
    /// Mind & Soul are worked out again after a burst of changes, not once per save.
    @State private var mindTask: Task<Void, Never>?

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
            .overlay(alignment: .bottom) { NowPlayingPill() }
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
                    // Another Binisoft app may have added or removed the AI key in the meantime.
                    app.ai.reload()
                    JournalStats.shared.refreshIfNewDay()
                    scheduleMerge(after: 0)
                    scheduleMindRefresh(after: 0)
                    consumePendingLaunch()
                    prefetchVoices()
                }
            }
            // The routine came back to full screen (its pill, Today, a link): it is no longer minimized.
            .onChange(of: app.isRoutinePresented) { _, shown in
                if shown { app.isRoutineMinimized = false }
            }
            .onChange(of: app.routine == nil) { _, gone in
                if gone { app.isRoutineMinimized = false }
            }
            // The practice and title are part of the notification too (changing them must reschedule).
            .onChange(of: reminders.map { "\($0.uuid)\($0.hour)\($0.minute)\($0.weekdaysRaw)\($0.isEnabled)\($0.practiceExternalID)\($0.title)" }) { _, _ in
                rescheduleReminders()
            }
            .onReceive(NotificationCenter.default.publisher(for: .mariaLaunchPractice)) { _ in consumePendingLaunch() }
            .onChange(of: SyncMonitor.shared.importCount) { _, _ in
                // Records just arrived from another device – merge seeded duplicates (off the main thread, only if
                // there are any) and bring the journal numbers up to date.
                scheduleMerge(after: 1.5)
                JournalStats.shared.setNeedsRefresh()
                scheduleMindRefresh(after: 2)
                prefetchVoices()
            }
            // A session, a mood or an import changed the history: Mind & Soul follow (once per burst).
            .onChange(of: JournalStats.shared.digest) { _, _ in
                scheduleMindRefresh(after: 1)
            }
            .onReceive(NotificationCenter.default.publisher(for: .mariaLaunchRoute)) { _ in consumePendingLaunch() }
            .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in rescheduleRoutineReminder() }
            .modifier(PracticeDeletionDialog())
    }

    /// The summary was closed some other way than "Done": nothing is left running. A minimized routine stays.
    private func routineDismissed() {
        if !app.isRoutineMinimized, let routine = app.routine, routine.phase == .finished {
            app.closeRoutine()
        }
    }

    /// Merges records that exist twice (seeded on two devices) in the background – once per burst.
    private func scheduleMerge(after delay: TimeInterval) {
        guard hasStarted else { return }
        mergeTask?.cancel()
        let container = context.container
        mergeTask = Task {
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            await LibraryService.deduplicateInBackground(container)
        }
    }

    /// Works out Mind & Soul again from what is saved now (journal, check-ins, sessions, routines, goals).
    private func scheduleMindRefresh(after delay: TimeInterval) {
        guard hasStarted else { return }
        mindTask?.cancel()
        let context = context
        mindTask = Task { @MainActor in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            await MindStore.shared.refresh(context: context)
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
            Tab(MainTab.rituals.title, systemImage: MainTab.rituals.symbol, value: MainTab.rituals) {
                NavigationStack(path: $app.ritualsPath) { RitualsView() }
            }
            Tab(MainTab.library.title, systemImage: MainTab.library.symbol, value: MainTab.library) {
                // Anchors ("How are you right now?") open inside the Library.
                NavigationStack(path: $app.libraryPath) { LibraryView() }
            }
            // Mind & Soul, the journal, the coach – and the session history, which has no tab of its own on iPhone.
            Tab(MainTab.mind.title, systemImage: MainTab.mind.symbol, value: MainTab.mind) {
                NavigationStack(path: $app.mindPath) { MindHomeView() }
            }
            Tab(value: MainTab.search, role: .search) {
                NavigationStack(path: $app.searchPath) { SearchView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // The history is a screen inside Mind on iPhone: whatever still asks for its tab lands there.
        .onChange(of: app.tab) { _, tab in
            if tab == .journal { app.openMind(.history) }
        }
        .fullScreenCover(isPresented: Binding(get: { !onboardingDone }, set: { onboardingDone = !$0 })) {
            OnboardingView(onFinish: { onboardingDone = true }, onSetUpVoice: setUpVoiceAfterWelcome)
        }
        #else
        NavigationSplitView {
            MacSidebar()
                .navigationSplitViewColumnWidth(min: 210, ideal: 230)
        } detail: {
            switch app.macSelection ?? .today {
            case .today: NavigationStack(path: $app.todayPath) { TodayView() }
            case .rituals: NavigationStack(path: $app.ritualsPath) { RitualsView() }
            case .library, .search: NavigationStack(path: $app.libraryPath) { LibraryView() }
            case .anchors: NavigationStack(path: $app.anchorsPath) { AnchorsView() }
            case .mind: NavigationStack(path: $app.mindPath) { MindHomeView() }
            case .journal: NavigationStack(path: $app.journalPath) { JournalView() }
            }
        }
        .sheet(isPresented: Binding(get: { !onboardingDone }, set: { onboardingDone = !$0 })) {
            OnboardingView(onFinish: { onboardingDone = true }, onSetUpVoice: setUpVoiceAfterWelcome)
                .frame(width: 620, height: 640)
        }
        #endif
    }

    /// The welcome closes, then Settings opens on Voice (a sheet can't appear while the welcome is still going away).
    private func setUpVoiceAfterWelcome() {
        onboardingDone = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            app.openSettings(.voice)
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private func startUp() async {
        #if os(iOS)
        WatchBridge.shared.syncRoutine()
        // The floating test-feedback button (TestFlight and Debug builds, or switched on in Settings › About).
        TestFeedbackBubble.place = { [app] in app.feedbackPlace }
        TestFeedbackBubble.refresh()
        #endif
        // Mind's journal, base and weekly checks (device-only files): read once, before a Mind screen needs them.
        MindStore.shared.load()
        app.ai.reload()
        // The history numbers (streaks, minutes, done today) are made in the background and kept up to date.
        JournalStats.shared.start(container: context.container)
        // Seeding parses the whole built-in library: on its own context, so the first screen stays responsive.
        await LibraryService.prepareLibrary(context.container)
        app.isLibraryReady = true
        hasStarted = true
        rescheduleReminders()
        rescheduleRoutineReminder()
        SharedSummary.update(context: context)
        consumePendingLaunch()
        // Today's Mind & Soul (and what goes to Hera) from what is saved now.
        scheduleMindRefresh(after: 0)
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
        // Only the practices reminders point to, and only their titles – not the whole library with its timelines.
        let ids = Set(reminders.map(\.practiceExternalID).filter { !$0.isEmpty })
        var titles: [String: String] = [:]
        if !ids.isEmpty {
            var descriptor = FetchDescriptor<Practice>()
            descriptor.propertiesToFetch = [\.externalID, \.title]
            for practice in (try? context.fetch(descriptor)) ?? [] where ids.contains(practice.externalID) && titles[practice.externalID] == nil {
                titles[practice.externalID] = practice.title
            }
        }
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
                ForEach([MainTab.today, .rituals, .library, .anchors, .mind, .journal], id: \.self) { tab in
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
                Button { app.sheet = .mindWrite(nil) } label: {
                    Label { Text(verbatim: tr("Write in your journal…", "Ins Tagebuch schreiben …")) } icon: { Image(systemName: "square.and.pencil") }
                }
                .buttonStyle(.plain)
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
            case .mindWrite(let promptID): MindJournalEditor(promptID: promptID, entryID: nil)
            case .mindEditEntry(let id): MindJournalEditor(promptID: nil, entryID: id)
            case .mindWeekly: MindWeeklyCheckView()
            case .mindPrompts: MindPromptPicker()
            #if DEBUG && os(iOS)
            case .debugWidgets(let page): WidgetGalleryScreen(pageName: page)
            #endif
            #if DEBUG
            case .debugBuddyGallery(let page): BuddyGalleryScreen(pageName: page)
            #endif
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
            Text(verbatim: tr("It disappears from all your devices – this can’t be undone. Your history stays.",
                              "Sie verschwindet von all deinen Geräten – das lässt sich nicht rückgängig machen. Dein Verlauf bleibt."))
        }
    }
}

/// Floating glass pill for a running session or routine while its full screen is hidden: what is on, how far it
/// is, pause – and a tap brings it back.
struct NowPlayingPill: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            // Also once a minimized session has ended: the completion (mood, note) is one tap away instead of lost.
            if let player = app.player, !app.isPlayerPresented, player.isActive || player.phase == .finished {
                PlayerPill(player: player)
            } else if let routine = app.routine, app.isRoutineMinimized, !app.isRoutinePresented,
                      routine.hasStarted || routine.phase == .finished {
                RoutinePill(model: routine)
            }
        }
        .padding(.horizontal, 20)
        #if os(iOS)
        .padding(.bottom, 72)
        #else
        .padding(.bottom, 16)
        .frame(maxWidth: 460)
        #endif
        .animation(Pace.ui, value: app.isPlayerPresented)
        .animation(Pace.ui, value: app.isRoutineMinimized)
    }
}

/// The shared look of the two pills: art, two lines, one trailing control; the whole pill opens the full screen.
private struct PillChrome<Art: View, Trailing: View>: View {
    let title: String
    let detail: String
    let openLabel: String
    let open: () -> Void
    @ViewBuilder var art: () -> Art
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    art()
                        .frame(width: 38, height: 38)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(verbatim: detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(verbatim: openLabel))
            trailing()
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 7)
        .glassEffect(.regular.interactive(), in: .capsule)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct PlayerPill: View {
    @Environment(AppModel.self) private var app
    let player: PlayerModel

    var body: some View {
        let finished = player.phase == .finished
        let segment: String = player.currentSegment?.title ?? ""
        let left = TimeCode.clock(player.remaining)
        let detail: String = finished
            ? tr("Finished – tap to reflect", "Fertig – tippen zum Nachspüren")
            : tr("\(segment) · \(left) left", "\(segment) · noch \(left)")
        PillChrome(title: player.spec.title,
                   detail: detail,
                   openLabel: tr("Opens the session", "Öffnet die Sitzung"),
                   open: { app.isPlayerPresented = true }) {
            PracticeArt(seed: player.spec.id, palette: player.spec.palette, motif: player.spec.artMotif)
        } trailing: {
            if finished {
                // Finished: a check mark in the success colour – the words in the line say it too.
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Tone.successText)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            } else {
                Button { player.togglePlay() } label: {
                    Image(systemName: player.phase == .playing ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.phase == .playing ? Text("Pause") : Text("Play"))
            }
        }
    }
}

private struct RoutinePill: View {
    @Environment(AppModel.self) private var app
    let model: RoutineRunModel

    var body: some View {
        let finished = model.phase == .finished
        let total = max(1, model.steps.count)
        let number = min(model.index + 1, total)
        let stepName: String = model.currentStep?.displayTitle ?? ""
        let progress: String = tr("step \(number) of \(total)", "Schritt \(number) von \(total)")
        let detail: String = finished
            ? tr("Finished – tap to see your morning", "Fertig – tippen für deinen Überblick")
            : stepName + " · " + progress
        PillChrome(title: model.routine.displayTitle,
                   detail: detail,
                   openLabel: tr("Opens the routine", "Öffnet die Routine"),
                   open: { app.restoreRoutine() }) {
            ZStack {
                SunriseSurface()
                Image(systemName: model.currentStep?.symbol ?? "sunrise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
        } trailing: {
            if finished {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Tone.successText)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            } else {
                Button { model.togglePause() } label: {
                    Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPaused ? Text(verbatim: tr("Resume", "Fortsetzen")) : Text("Pause"))
            }
        }
    }
}

/// A short confirmation at the top ("Deleted", "Saved"): words on a solid raised capsule – readable on any page.
struct ToastView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let toast = app.toast {
            Text(toast)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Tone.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background {
                    Capsule()
                        .fill(Tone.surfaceRaised)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 12, y: 4)
                }
                .overlay {
                    Capsule()
                        .strokeBorder(Tone.divider, lineWidth: 1)
                        .opacity(colorScheme == .dark ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, Gap.page)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { app.toast = nil }
        }
    }
}
