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

    func play(_ practice: Practice, context: ModelContext, style: VoiceStyle? = nil, contextTitle: String? = nil) {
        // Breathing choices made on this device (quick mode, own cycles) apply wherever the practice starts.
        play(spec: BreathingStore.apply(to: practice.spec), practice: practice, context: context, style: style, contextTitle: contextTitle)
    }

    func play(spec: PracticeSpec, practice: Practice? = nil, context: ModelContext, style: VoiceStyle? = nil, contextTitle: String? = nil) {
        // Always stop the previous player – also while it is still preparing or counting down.
        if let current = player {
            current.tearDown(log: current.isActive)
        }
        if routine != nil { closeRoutine(save: true) }
        player = PlayerModel(spec: spec, practice: practice, voice: voice, context: context, styleOverride: style, contextTitle: contextTitle)
        Haptics.play(.medium)
        if sheet != nil {
            // The player can't appear on top of an open sheet: close the sheet first.
            sheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.isPlayerPresented = true
            }
        } else {
            isPlayerPresented = true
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
            show(tr("Couldn’t find this prayer.", "Dieses Gebet wurde nicht gefunden."))
            return
        }
        if let current = player {
            current.tearDown(log: current.isActive)
            isPlayerPresented = false
            player = nil
        }
        routine?.tearDown()
        let model = RoutineRunModel(routine: RoutineStore.shared.resolved(chosen), voice: voice, context: context)
        routine = model
        Haptics.play(.medium)
        model.start()
        presentRoutine()
    }

    private func presentRoutine() {
        if sheet != nil {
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
    func closeRoutine(save: Bool = false) {
        if save, let routine, routine.phase == .running, routine.hasStarted {
            routine.finish(save: true)
        }
        routine?.tearDown()
        isRoutinePresented = false
        routine = nil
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
        guard url.scheme == "maria" else { return }
        let host = url.host() ?? ""
        let rest = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "play":
            if let id = rest.first { startPractice(externalID: id, context: context) }
        case "breathe": sheet = .breathe
        case "timer": sheet = .timer
        case "import": sheet = .importCSV(nil)
        case "checkin": sheet = .checkIn
        case "focus": focus.start()
        case "journal": tab = .journal; macSelection = .journal
        case "routine":
            if rest.first == "edit" {
                sheet = .routineEditor
            } else if let id = rest.first {
                startRoutine(context: context, id: id)
            } else {
                startRoutine(context: context)
            }
        case "prayers": sheet = .prayers
        default: break
        }
    }

    func show(_ message: String) {
        toast = message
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
}
