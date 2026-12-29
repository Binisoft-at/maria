#if DEBUG
import SwiftUI
import SwiftData
import MariaCore

/// Debug-only hooks for `scripts/ci/screenshots.sh`: `-MariaScreenshot <screen>` opens a screen,
/// `-MariaDemoData` fills the journal and library with realistic sample data. Never part of TestFlight builds.
/// The empty-state screens (`today-first-use`, `journal-empty`) take the journal out of the local screenshot store
/// instead; the next screen with demo data puts it back (`ScreenshotDemo.insertLogs`). `search-empty` reads its query
/// from `-MariaSearchQuery <text>` (the search screen picks it up in Debug builds). The Mind screens (`mind…`,
/// `coach…`) fill their own demo data first (`MindDemo`); `mind-empty` takes it out again.
enum ScreenshotMode {
    static var screen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-MariaScreenshot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var wantsDemoData: Bool { ProcessInfo.processInfo.arguments.contains("-MariaDemoData") }

    @MainActor
    static func prepare(app: AppModel, context: ModelContext) async {
        guard let screen else { return }
        if showsEmptyJournal(screen) {
            // A first visit / an empty journal: no sessions, nothing played yet (local screenshot store only).
            ScreenshotDemo.removeLogs(context)
        } else if wantsDemoData {
            insertDemoData(context)
        }
        // Let the navigation stacks mount before pushing onto them.
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        func practice(_ id: String) -> Practice? { LibraryService.practice(externalID: id, in: context) }
        switch screen {
        case "today":
            // The whole morning (with prayer and incantations) for the 07:30 shot's routine card.
            fillDemoRoutine()
            fillDemoPrayers()
            ScreenshotDemo.fillIncantations()
            app.tab = .today
        case "library": app.tab = .library
        case "detail":
            app.tab = .library
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if let p = practice("ultra-rest-short") { app.libraryPath.append(p) }
        case "detail-breathing":
            // 4-7-8 set to quick with four cycles – the way you'd do it between two meetings.
            BreathingStore.save(BreathingOptions(mode: .quick, cycles: [4]), for: "relax-478")
            app.tab = .library
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if let p = practice("relax-478") { app.libraryPath.append(p) }
        case "anchors": app.openAnchors()
        case "rituals":
            fillDemoRoutine()
            fillDemoPrayers()
            ScreenshotDemo.fillIncantations()
            app.openRituals()
        case "journal": app.openJournal()
        case "search": app.tab = .search
        case "import": app.sheet = .aiPrompt(.fromDocument)
        case "breathe": app.sheet = .breathe
        case "settings": app.sheet = .settings
        case "settings-voice": app.openSettings(.voice)
        case "checkin": app.sheet = .checkIn
        case "checkin-result":
            app.sheet = .checkInPreset(CheckInAnswers(energy: 5, pleasantness: 2, mind: [.racing, .worried], body: [.tense, .shallowBreath], need: .calm, minutes: 5))
        case "player-ready":
            // Every start runs at once now: hold the arrival countdown still for the shot.
            if let p = practice("ultra-rest-short") {
                app.play(p, context: context)
                app.player?.debugHoldCountdown()
            }
        case "player":
            if let p = practice("ultra-rest-short") {
                app.play(p, context: context)
                app.player?.moodBefore = 3
                app.player?.begin()
            }
        case "player-breath":
            if let p = practice("box-breathing") {
                app.play(p, context: context)
                app.player?.begin()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                app.player?.jump(to: 1)
            }
        case "completion":
            if let p = practice("morning-arrival") {
                app.play(p, context: context)
                app.player?.debugShowCompletion()
            }
        case "routine-plank", "routine-shower", "routine-prayer":
            fillDemoRoutine()
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            switch screen {
            case "routine-plank": app.routine?.debugJump(to: "plank", elapsed: 340)
            case "routine-shower": app.routine?.debugJump(to: "cold-shower", elapsed: 48)
            default: app.routine?.debugJump(to: "prayer", elapsed: 24)
            }
        case "routine-breathing":
            fillDemoRoutine()
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            app.routine?.debugBreathing(round: 2, at: 51.5, holds: [72])
        case "routine-summary":
            fillDemoRoutine()
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            app.routine?.debugShowSummary()
        case "routine-editor":
            fillDemoRoutine()
            app.sheet = .routineEditor
        case "prayers":
            fillDemoPrayers()
            app.openRituals(.prayers)
        case "incantations":
            ScreenshotDemo.fillIncantations()
            app.openRituals(.incantations)
        case "prayer-run":
            fillDemoPrayers()
            if let first = RoutineStore.shared.prayers.first {
                app.startRoutine(context: context, id: first.id)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                app.routine?.debugJump(to: "prayer", elapsed: 30)
            }
        case "routine-leftout":
            // A step switched on but still empty: the run leaves it out and offers "Add".
            fillDemoRoutine()
            var routine = RoutineStore.shared.morning
            if let i = routine.steps.firstIndex(where: { $0.id == "prayer" }) {
                routine.steps[i].isEnabled = true
                routine.steps[i].prayer.parts = []
            }
            RoutineStore.shared.save(routine)
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        case "routine-shower-final":
            // The cold shower's last seconds: counted out loud, the edge flaring once a second, the digits warm.
            fillDemoRoutine()
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if let run = app.routine, let shower = run.steps.first(where: { $0.id == "cold-shower" }) {
                let target = Double(RoutineRunModel.rememberedTarget(for: shower))
                run.debugJump(to: shower.id, elapsed: max(1, target - 6.95))
                run.debugFreeze()
            }
        case "routine-done":
            // A step clearly ends: "Done!", its time, one line about it and what comes next.
            fillDemoRoutine()
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            app.routine?.debugShowDone(stepID: "plank", elapsed: 312)
        case "routine-undo":
            // Just went on with a tap: "Undo" on the next step for a few seconds.
            fillDemoRoutine()
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            app.routine?.debugShowUndo(from: "cold-shower", elapsed: 120)
        case "routine-overview":
            // The steps of the run: back to a finished one, the ones ahead reordered for this run.
            fillDemoRoutine()
            app.startRoutine(context: context)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if let run = app.routine {
                run.debugJump(to: "teeth", elapsed: 34)
                run.moveUpcoming(from: IndexSet(integer: 1), to: 0)
                run.debugFreeze()
                run.isOverviewShown = true
            }
            try? await Task.sleep(nanoseconds: 800_000_000)
        case "routine-editor-reorder":
            // "Reorder" in the editor: drag handles on every step.
            fillDemoRoutine()
            RoutineEditorView.debugReorder = true
            app.sheet = .routineEditor
        case "today-first-use":
            // Nothing of your own yet: Maria's card on Today says "Pick a session that suits you today."
            ScreenshotDemo.clearRituals()
            UserDefaults.standard.removeObject(forKey: CheckInStore.key)
            app.tab = .today
        case "today-reentry":
            // Back after a pause: the journal ends three days ago – "You can start with a short moment.", no flame.
            let today = Calendar.current.startOfDay(for: Date())
            if let start = Calendar.current.date(byAdding: .day, value: -2, to: today) {
                ScreenshotDemo.removeLogs(context, since: start)
            }
            fillDemoRoutine()
            app.tab = .today
        case "journal-empty":
            app.openJournal()
        case "prayers-empty":
            // The prayer list (and the incantations) before anything is imported.
            RoutineStore.shared.savePrayers([])
            RoutineStore.shared.saveIncantations([])
            app.openRituals(.prayers)
        case "search-empty":
            // A search that finds nothing; the query comes from -MariaSearchQuery.
            app.tab = .search
        // Mind & Soul: every screen with the demo journal, weekly checks, base and check-ins (MindDemo).
        case "mind":
            await MindDemo.prepare(context: context)
            app.openMind()
        case "mind-score", "mind-soul":
            await MindDemo.prepare(context: context)
            let side: MindSide = screen == "mind-score" ? .mind : .soul
            app.openMind(.score(side))
        case "mind-journal":
            await MindDemo.prepare(context: context)
            app.openMind(.journal)
        case "mind-write":
            await MindDemo.prepare(context: context)
            app.openMind()
            try? await Task.sleep(nanoseconds: 800_000_000)
            let promptID: String? = MindPrompts.prompt(id: "gratitude-three") != nil ? "gratitude-three" : MindPrompts.all.first?.id
            app.sheet = .mindWrite(promptID)
        case "mind-privacy":
            // The newest entry in the editor's second step: "What may Maria read?"
            await MindDemo.prepare(context: context)
            app.openMind()
            try? await Task.sleep(nanoseconds: 800_000_000)
            if let newest = MindStore.shared.entries.first {
                MindDemo.openPrivacyStep = true
                app.sheet = .mindEditEntry(newest.id)
            }
        case "mind-weekly":
            await MindDemo.prepare(context: context)
            app.openMind()
            try? await Task.sleep(nanoseconds: 800_000_000)
            app.sheet = .mindWeekly
        case "mind-profile":
            await MindDemo.prepare(context: context)
            app.openMind(.profile)
        case "coach":
            // The made-up chat (MindDemo.coachTranscript).
            await MindDemo.prepare(context: context)
            app.openMind(.coach)
        case "coach-setup":
            // The chat before the first message, with the setup for the key.
            await MindDemo.prepare(context: context)
            MindDemo.coachEmpty = true
            app.openMind(.coach)
        case "today-feedback-button":
            // Today with the floating feedback button (one note waiting to be exported).
            #if os(iOS)
            TestFeedbackStore.shared.showDemo()
            TestFeedbackBubble.showForScreenshot()
            #endif
        case "test-feedback":
            // The test notes with made-up entries (in memory), opened like the floating button opens them.
            #if os(iOS)
            TestFeedbackStore.shared.showDemo()
            TestFeedbackBubble.present()
            #endif
        case "mind-empty":
            // Mind before anything is written or checked (the session history stays).
            MindDemo.clear()
            await MindStore.shared.refresh(context: context)
            app.openMind()
        case "buddy-gallery", "buddy-components", "buddy-tokens":
            // The buddy design pieces in one sheet, page by page (figure; cards and buttons; tokens and states).
            app.sheet = .debugBuddyGallery(screen)
            try? await Task.sleep(nanoseconds: 800_000_000)
        #if os(iOS)
        case "widgets", "widgets-live":
            fillDemoRoutine()
            fillDemoPrayers()
            ScreenshotDemo.fillIncantations()
            app.sheet = .debugWidgets(screen)
            try? await Task.sleep(nanoseconds: 800_000_000)
        #endif
        default:
            break
        }
        signalReady(screen)
    }

    /// Screens that show an empty journal (they never get the demo sessions).
    static func showsEmptyJournal(_ screen: String) -> Bool {
        screen.hasSuffix("-first-use") || screen == "journal-empty"
    }

    @MainActor private static func fillDemoRoutine() { ScreenshotDemo.fillRoutine() }
    @MainActor private static func fillDemoPrayers() { ScreenshotDemo.fillPrayers() }
    private static func signalReady(_ screen: String) { ScreenshotDemo.signalReady(screen) }
    @MainActor static func insertDemoData(_ context: ModelContext) { ScreenshotDemo.insertLogs(context) }
}
#endif
