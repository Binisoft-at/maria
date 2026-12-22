import SwiftUI
import SwiftData
import Observation
import MariaCore

enum MainTab: String, Hashable, CaseIterable {
    case today, library, anchors, journal, search

    var title: String {
        switch self {
        case .today: return String(localized: "Today")
        case .library: return String(localized: "Library")
        case .anchors: return String(localized: "Anchors")
        case .journal: return String(localized: "Journal")
        case .search: return String(localized: "Search")
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.horizon"
        case .library: return "square.stack"
        case .anchors: return "lifepreserver"
        case .journal: return "book.closed"
        case .search: return "magnifyingglass"
        }
    }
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
    case prayers
    case incantations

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
    var toast: String?
    /// A practice of your own waiting for "Delete" to be confirmed (RootView asks).
    var practicePendingDeletion: Practice?
    var libraryCollectionFilter: String?
    var todayPath = NavigationPath()
    var libraryPath = NavigationPath()
    var anchorsPath = NavigationPath()
    var journalPath = NavigationPath()
    var searchPath = NavigationPath()

    let voice = VoiceService()
    let focus = FocusTimer()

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
                // Ended, not lost: what was done is in the journal.
                show(tr("“\(running.routine.displayTitle)” ended – saved to your journal.", "„\(running.routine.displayTitle)“ beendet – im Tagebuch gespeichert."))
            }
        }
        let model = PlayerModel(spec: spec, practice: practice, voice: voice, context: context, styleOverride: style, contextTitle: contextTitle)
        player = model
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

    /// `discard: true` ends a running session without writing it to the journal or Health.
    func closePlayer(discard: Bool = false) {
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
                // Ended, not lost: the session so far is in the journal.
                show(tr("“\(current.spec.title)” ended – saved to your journal.", "„\(current.spec.title)“ beendet – im Tagebuch gespeichert."))
            }
            isPlayerPresented = false
            player = nil
        }
        routine?.tearDown()
        let model = RoutineRunModel(routine: RoutineStore.shared.resolved(chosen), voice: voice, context: context)
        routine = model
        Haptics.play(.medium)
        // Makes the voice first if lines are missing (shown on the routine screen), then starts.
        model.prepareAndStart()
        presentRoutine(afterCover: playerWasShown)
    }

    private func presentRoutine(afterCover: Bool = false) {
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
        routine?.tearDown()
        isRoutinePresented = false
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

    func startPractice(externalID: String, context: ModelContext) {
        if let practice = LibraryService.practice(externalID: externalID, in: context) {
            play(practice, context: context)
            if externalID == focus.dueBreakPracticeID { focus.completeBreak() }
        } else {
            show(String(localized: "Couldn’t find “\(externalID)”."))
        }
    }

    // MARK: Deep links: maria://play/<id>, maria://breathe, maria://timer, maria://import, maria://focus,
    // maria://routine, maria://routine/edit, maria://routine/<prayer id>, maria://prayers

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
        case "journal": tab = .journal; macSelection = .journal
        case "routine":
            if rest.first == "edit" {
                present(.routineEditor)
            } else if let id = rest.first {
                startRoutine(context: context, id: id)
            } else {
                startRoutine(context: context)
            }
        case "prayers": present(.prayers)
        case "incantations": present(.incantations)
        default: break
        }
    }

    /// Opens a sheet from a deep link, Siri or a notification. A sheet can't appear over the full-screen
    /// player, so a running session shrinks to its pill first (it keeps playing).
    func present(_ route: SheetRoute) {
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
