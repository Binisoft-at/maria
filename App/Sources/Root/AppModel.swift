import SwiftUI
import SwiftData
import Observation
import MariaCore
import BinisoftKit

/// Tabs on iPhone (Today · Rituals · Library · Mind · Search) and the Mac sidebar, which also lists Anchors and the
/// session history – on iPhone the anchors live inside the Library and the history inside Mind.
enum MainTab: String, Hashable, CaseIterable {
    case today, rituals, library, anchors, mind, journal, search

    var title: String {
        switch self {
        case .today: return String(localized: "Today")
        case .rituals: return tr("Rituals", "Rituale")
        case .library: return String(localized: "Library")
        case .anchors: return String(localized: "Anchors")
        case .mind: return "Mind"
        // The log of sessions ("History"); the writing journal lives in Mind.
        case .journal: return tr("History", "Verlauf")
        case .search: return String(localized: "Search")
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.horizon"
        case .rituals: return "sunrise"
        case .library: return "square.stack"
        case .anchors: return "lifepreserver"
        case .mind: return "brain.head.profile"
        case .journal: return "book.closed"
        case .search: return "magnifyingglass"
        }
    }
}

/// Screens pushed on the Rituals tab (maria://prayers, maria://incantations).
enum RitualRoute: Hashable {
    case prayers, incantations
    /// One prayer or incantation of your lists, by routine id.
    case prayer(String)
    case incantation(String)
}

/// Screens pushed on the Mind tab (maria://mind, maria://coach).
enum MindRoute: Hashable {
    /// The Mind or the Soul score with its parts and the last 28 days.
    case score(MindSide)
    /// Every journal entry.
    case journal
    case entry(UUID)
    /// The base, goals and notes Maria keeps.
    case profile
    /// The session history (on the Mac it is also a sidebar entry).
    case history
    /// The chat with Maria, the AI coach.
    case coach
}

/// Screens pushed on the Library tab.
enum LibraryRoute: Hashable {
    /// "How are you right now?" – the anchors for hard moments.
    case anchors
    /// Every practice of one kind ("See all" on a shelf).
    case kind(PracticeKind)
}

enum SheetRoute: Identifiable {
    case newPractice(PracticeKind)
    case editPractice(Practice)
    case importCSV(String?)
    case aiPrompt(AIPrompt.Preset?)
    case breathe
    case timer
    case logEntry(SessionLog?)
    case settings
    case guide
    case newSituation
    case editSituation(Situation)
    case newCollection
    case checkIn
    /// Opens straight on the result (screenshots, "check in again" with the same answers).
    case checkInPreset(CheckInAnswers)
    case routineEditor
    /// Kept for links from older builds and other screens; the lists themselves live on the Rituals tab now.
    case prayers
    case incantations
    /// A new journal entry: a prompt id, or nil for free writing.
    case mindWrite(String?)
    case mindEditEntry(UUID)
    /// The weekly Mind & Soul check.
    case mindWeekly
    /// Choose a journal question.
    case mindPrompts
    #if DEBUG && os(iOS)
    /// Screenshot runs only: the widgets drawn with their real views.
    case debugWidgets(String)
    #endif
    #if DEBUG
    /// Screenshot runs only: the buddy design pieces (figure, components, tokens) for a light/dark review.
    case debugBuddyGallery(String)
    #endif

    var id: String {
        switch self {
        case .newPractice(let kind): return "new-\(kind.rawValue)"
        case .editPractice(let p): return "edit-\(p.uuid)"
        case .importCSV: return "import"
        case .aiPrompt: return "ai"
        case .breathe: return "breathe"
        case .timer: return "timer"
        case .logEntry(let log): return "log-\(log?.uuid.uuidString ?? "new")"
        case .settings: return "settings"
        case .guide: return "guide"
        case .newSituation: return "new-situation"
        case .editSituation(let s): return "situation-\(s.uuid)"
        case .newCollection: return "new-collection"
        case .checkIn: return "checkin"
        case .checkInPreset: return "checkin-preset"
        case .routineEditor: return "routine-editor"
        case .prayers: return "prayers"
        case .incantations: return "incantations"
        case .mindWrite(let promptID): return "mind-write-\(promptID ?? "free")"
        case .mindEditEntry(let id): return "mind-edit-\(id.uuidString)"
        case .mindWeekly: return "mind-weekly"
        case .mindPrompts: return "mind-prompts"
        #if DEBUG && os(iOS)
        case .debugWidgets(let page): return "debug-widgets-\(page)"
        #endif
        #if DEBUG
        case .debugBuddyGallery(let page): return "debug-buddy-\(page)"
        #endif
        }
    }
}

/// App-wide state: navigation, the running session, voice, focus timer.
@MainActor
@Observable
final class AppModel {
    var tab: MainTab = .today
    var macSelection: MainTab? = .today
    var sheet: SheetRoute?
    var player: PlayerModel?
    var isPlayerPresented = false
    /// The running morning routine (full screen on iPhone, a sheet on the Mac).
    var routine: RoutineRunModel?
    var isRoutinePresented = false
    /// The running routine shrank to its pill (it keeps running); `restoreRoutine()` brings it back.
    var isRoutineMinimized = false
    /// The built-in library is in place (seeding runs in the background at launch): empty states can tell
    /// "still loading" from "really empty".
    var isLibraryReady = false
    /// The Settings page to open when the Settings sheet appears (a "Set up the voice" button elsewhere).
    var pendingSettingsPage: SettingsPage?
    var toast: String?
    /// A practice of your own waiting for "Delete" to be confirmed (RootView asks).
    var practicePendingDeletion: Practice?
    var libraryCollectionFilter: String?
    var todayPath = NavigationPath()
    var ritualsPath = NavigationPath()
    var libraryPath = NavigationPath()
    var anchorsPath = NavigationPath()
    var journalPath = NavigationPath()
    var mindPath = NavigationPath()
    var searchPath = NavigationPath()

    let voice = VoiceService()
    let focus = FocusTimer()
    /// The key, model, consent and usage for Maria, the AI coach (BinisoftKit). Nothing is sent without consent;
    /// `SentLogTransport` keeps a readable copy of what went out ("What Claude gets").
    let ai = AIService(appName: "Maria", consentVersion: CoachConsent.version, transport: SentLogTransport.shared)

    @ObservationIgnored private var toastTask: Task<Void, Never>?

    // MARK: Playing

    /// Starts a practice. Every start runs at once (`autoBegin`): the player opens on its short arrival countdown –
    /// there is no extra "Begin" to tap.
    func play(_ practice: Practice, context: ModelContext, style: VoiceStyle? = nil, contextTitle: String? = nil, autoBegin: Bool = true) {
        // Breathing choices made on this device (quick mode, own cycles) apply wherever the practice starts.
        play(spec: BreathingStore.apply(to: practice.spec), practice: practice, context: context, style: style, contextTitle: contextTitle, autoBegin: autoBegin)
    }

    func play(spec: PracticeSpec, practice: Practice? = nil, context: ModelContext, style: VoiceStyle? = nil, contextTitle: String? = nil, autoBegin: Bool = true) {
        // Always stop the previous player – also while it is still preparing or counting down.
        if let current = player {
            current.tearDown(log: current.isActive)
        }
        // The routine's full-screen cover has to be gone before the player's can appear.
        let routineWasShown = isRoutinePresented
        if let running = routine {
            let wasRunning = running.phase == .running && running.hasStarted
            closeRoutine(save: true)
            if wasRunning && running.didLog {
                // Ended, not lost: what was done is in the history.
                show(tr("“\(running.routine.displayTitle)” ended – saved to your history.", "„\(running.routine.displayTitle)“ beendet – im Verlauf gespeichert."))
            }
        }
        let model = PlayerModel(spec: spec, practice: practice, voice: voice, context: context, styleOverride: style, contextTitle: contextTitle)
        player = model
        // Handoff to the other devices and, on the iPhone, Siri suggestions.
        MariaActivity.beginPractice(id: practice?.externalID ?? "", title: practice?.title ?? spec.title)
        Haptics.play(.medium)
        if sheet != nil || routineWasShown {
            // The player can't appear on top of an open sheet: close the sheet first.
            sheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                // Closed or replaced in the meantime: never present an empty cover or start a stale session.
                guard let self, let current = self.player, current === model else { return }
                self.isPlayerPresented = true
                // Only from the start: begun in the meantime (Siri's "start right away"), a second begin() would
                // skip the arrival countdown.
                if autoBegin && model.phase == .ready { model.begin() }
            }
        } else {
            isPlayerPresented = true
            if autoBegin { model.begin() }
        }
    }

    /// `discard: true` ends a running session without writing it to the history or Health.
    func closePlayer(discard: Bool = false) {
        if player != nil { MariaActivity.end() }
        player?.tearDown(log: !discard)
        isPlayerPresented = false
        player = nil
    }

    func minimizePlayer() {
        isPlayerPresented = false
    }

    // MARK: Morning routine

    /// Starts the morning routine or a prayer of your list – or brings the running one back.
    func startRoutine(context: ModelContext, id: String = Routine.morningID) {
        if let routine, routine.phase == .running, routine.hasStarted {
            if routine.routine.id != id {
                show(tr("“\(routine.routine.displayTitle)” is still running.", "„\(routine.routine.displayTitle)“ läuft noch."))
            }
            presentRoutine()
            return
        }
        guard let chosen = RoutineStore.shared.routine(id) else {
            show(tr("Couldn’t find it – maybe it was deleted.", "Nicht gefunden – vielleicht wurde es gelöscht."))
            return
        }
        // The player's full-screen cover has to be gone before the routine's can appear.
        let playerWasShown = isPlayerPresented
        if let current = player {
            let wasActive = current.isActive
            current.tearDown(log: wasActive)
            if wasActive && current.didLog {
                // Ended, not lost: the session so far is in the history.
                show(tr("“\(current.spec.title)” ended – saved to your history.", "„\(current.spec.title)“ beendet – im Verlauf gespeichert."))
            }
            isPlayerPresented = false
            player = nil
        }
        routine?.tearDown()
        let model = RoutineRunModel(routine: RoutineStore.shared.resolved(chosen), voice: voice, context: context)
        routine = model
        MariaActivity.beginRoutine(chosen)
        // Its wake-up call (shown, or put off "in 10 minutes") has done its job.
        if chosen.id == Routine.morningID { NotificationService.shared.routineStarted() }
        Haptics.play(.medium)
        // Makes the voice first if lines are missing (shown on the routine screen), then starts.
        model.prepareAndStart()
        presentRoutine(afterCover: playerWasShown)
    }

    private func presentRoutine(afterCover: Bool = false) {
        isRoutineMinimized = false
        if sheet != nil || afterCover {
            // Full-screen covers can't appear on top of an open sheet: close the sheet first.
            sheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                guard let self, self.routine != nil else { return }
                self.isRoutinePresented = true
            }
        } else {
            isRoutinePresented = true
        }
    }

    /// Closes the routine. `save: true` first ends a running routine and keeps what was done.
    /// `then` opens a sheet once the routine's screen is gone (e.g. "Add" on a prayer that has no text yet).
    func closeRoutine(save: Bool = false, then route: SheetRoute? = nil) {
        if save, let routine, routine.phase == .running, routine.hasStarted {
            routine.finish(save: true)
        }
        let wasShown = isRoutinePresented
        if routine != nil { MariaActivity.end() }
        routine?.tearDown()
        isRoutinePresented = false
        isRoutineMinimized = false
        routine = nil
        guard let route else { return }
        if wasShown {
            // A sheet can't appear while the full-screen cover is still leaving.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.present(route)
            }
        } else {
            present(route)
        }
    }

    /// The routine's screen slides away; the run goes on and a pill above the tab bar brings it back.
    func minimizeRoutine() {
        guard routine != nil else { return }
        isRoutineMinimized = true
        isRoutinePresented = false
    }

    /// Brings a minimized routine back to full screen.
    func restoreRoutine() {
        guard routine != nil else { return }
        isRoutineMinimized = false
        presentRoutine()
    }

    // MARK: Navigation

    /// Covers and sheets step aside so a tab can show what was asked for (a running session keeps going in its pill).
    private func revealTabs() {
        sheet = nil
        if isPlayerPresented { isPlayerPresented = false }
        if isRoutinePresented {
            isRoutineMinimized = true
            isRoutinePresented = false
        }
    }

    /// The Rituals tab, optionally straight on the prayer or incantation list.
    func openRituals(_ route: RitualRoute? = nil) {
        revealTabs()
        tab = .rituals
        macSelection = .rituals
        var path = NavigationPath()
        if let route { path.append(route) }
        ritualsPath = path
    }

    /// "How are you right now?" – inside the Library on iPhone, its own sidebar entry on the Mac.
    func openAnchors() {
        revealTabs()
        #if os(macOS)
        macSelection = .anchors
        #else
        tab = .library
        var path = NavigationPath()
        path.append(LibraryRoute.anchors)
        libraryPath = path
        #endif
    }

    /// The Library tab (on the Mac its sidebar entry) at its start – e.g. "Choose a session" on Today.
    func openLibrary() {
        revealTabs()
        tab = .library
        macSelection = .library
        libraryPath = NavigationPath()
    }

    /// The session history: inside Mind on iPhone (it has no tab of its own any more), its sidebar entry on the Mac.
    func openJournal() {
        #if os(macOS)
        revealTabs()
        tab = .journal
        macSelection = .journal
        #else
        openMind(.history)
        #endif
    }

    /// The Mind tab (on the Mac its sidebar entry), optionally straight on one of its screens.
    func openMind(_ route: MindRoute? = nil) {
        revealTabs()
        tab = .mind
        macSelection = .mind
        var path = NavigationPath()
        if let route { path.append(route) }
        mindPath = path
    }

    /// The chat with Maria, the AI coach.
    func openCoach() {
        openMind(.coach)
    }

    /// Settings, optionally on one page (e.g. Voice from a "Set up the voice" button).
    func openSettings(_ page: SettingsPage? = nil) {
        pendingSettingsPage = page
        present(.settings)
    }

    func startPractice(externalID: String, context: ModelContext) {
        // Every start begins on its own now (a short arrival countdown), so Siri's "start right away" needs nothing
        // extra – the wish is only taken so it can't leak into a later start.
        _ = IntentBridge.takeAutoBegin(for: externalID)
        if let practice = LibraryService.practice(externalID: externalID, in: context) {
            play(practice, context: context)
            if externalID == focus.dueBreakPracticeID { focus.completeBreak() }
        } else {
            show(String(localized: "Couldn’t find “\(externalID)”."))
        }
    }

    // MARK: Deep links: maria://play/<id>, maria://breathe, maria://timer, maria://import, maria://focus,
    // maria://routine, maria://routine/edit, maria://routine/<prayer id>, maria://prayers, maria://incantations,
    // maria://rituals, maria://anchors, maria://settings, maria://journal (the session history),
    // maria://mind[/journal|profile|history|coach|weekly|score/<mind|soul>], maria://coach, maria://write[/<prompt id>]

    func handle(url: URL, context: ModelContext) {
        if ContentPack.canOpen(url) {
            openContentPack(url)
            return
        }
        guard url.scheme == "maria" else { return }
        let host = url.host() ?? ""
        let rest = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "play":
            if let id = rest.first { startPractice(externalID: id, context: context) }
        case "breathe": present(.breathe)
        case "timer": present(.timer)
        case "import": present(.importCSV(nil))
        case "checkin": present(.checkIn)
        case "focus":
            // Siri or a shortcut asked again while a block is running: keep the running one.
            if case .working = focus.state {
                show(tr("A focus block is already running.", "Ein Fokusblock läuft bereits."))
            } else {
                focus.start()
                show(tr("Focus block started – Maria calls you for the break.", "Fokusblock gestartet – Maria ruft dich zur Pause."))
            }
        case "journal":
            revealTabs()
            openJournal()
        case "mind":
            // The weekly check is a sheet, not a screen inside Mind (Hera's tip links to maria://mind/weekly).
            if rest.first == "weekly" {
                present(.mindWeekly)
            } else {
                openMind(mindRoute(rest))
            }
        case "coach": openCoach()
        case "write":
            // A prompt id that this build doesn't know opens free writing.
            var promptID: String?
            if let id = rest.first, MindPrompts.prompt(id: id) != nil { promptID = id }
            present(.mindWrite(promptID))
        case "routine":
            if rest.first == "edit" {
                present(.routineEditor)
            } else if let id = rest.first {
                startRoutine(context: context, id: id)
            } else {
                startRoutine(context: context)
            }
        case "prayers": openRituals(.prayers)
        case "incantations": openRituals(.incantations)
        case "rituals": openRituals()
        case "anchors": openAnchors()
        case "settings": openSettings()
        case "today", "home":
            revealTabs()
            tab = .today
            macSelection = .today
        case "now":
            // A Live Activity: back to what is running, never a restart.
            if player != nil {
                isPlayerPresented = true
            } else if routine != nil {
                restoreRoutine()
            } else {
                revealTabs()
                tab = .today
                macSelection = .today
            }
        default: break
        }
    }

    /// maria://mind/<screen>: the screen inside Mind, nil for its start.
    private func mindRoute(_ rest: [String]) -> MindRoute? {
        switch rest.first ?? "" {
        case "journal": return .journal
        case "profile": return .profile
        case "history": return .history
        case "coach": return .coach
        case "score": return .score(rest.count > 1 && rest[1] == "soul" ? .soul : .mind)
        default: return nil
        }
    }

    /// Opens a sheet from a deep link, Siri or a notification. A sheet can't appear over the full-screen
    /// player, so a running session shrinks to its pill first (it keeps playing).
    func present(_ route: SheetRoute) {
        // The ritual lists are screens of the Rituals tab now, not sheets.
        switch route {
        case .prayers:
            openRituals(.prayers)
            return
        case .incantations:
            openRituals(.incantations)
            return
        default:
            break
        }
        if isRoutinePresented {
            // The same for a running routine: it shrinks to its pill and goes on.
            isRoutineMinimized = true
            isRoutinePresented = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.sheet = route
            }
            return
        }
        guard isPlayerPresented else {
            sheet = route
            return
        }
        isPlayerPresented = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            self?.sheet = route
        }
    }

    /// Your own prayers and recordings, opened from the share sheet, Files or Finder.
    func openContentPack(_ url: URL) {
        Task { @MainActor in
            do {
                let summary = try await ContentPack.open(url)
                Haptics.play(.success)
                show(summary.message)
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    func show(_ message: String) {
        toast = message
        // The toast is visual only – VoiceOver users hear it.
        AccessibilityNotification.Announcement(message).post()
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }
}

/// Handoff between App Intents / notifications and the UI.
@MainActor
enum PendingLaunch {
    static var practiceID: String?
    static var route: String?
    /// A maria:// link that arrived before RootView finished starting up.
    static var url: URL?
}
