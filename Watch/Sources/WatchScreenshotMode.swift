#if DEBUG
import SwiftUI
import SwiftData
import MariaCore

/// Debug-only hooks for `scripts/ci/watch-screenshots.sh`: `-MariaScreenshot <screen>` opens a watch screen,
/// `-MariaDemoData` fills the journal, the routine and the prayer list with made-up sample data, `-MariaHour <h>`
/// sets the hour the home screen picks for, `-MariaDimmed YES` shows the screen as in Always-On and `-MariaPage <name>`
/// turns a run, the breathing setup or a summary to one of its pages (time, pulse, mood, more, rhythm, fact-cold …).
/// Never part of TestFlight builds.
extension Notification.Name {
    /// Screenshot runs: the running routine shows its "End the routine?" question.
    static let mariaDebugAskToEnd = Notification.Name("maria.debug.askToEnd")
    /// Screenshot runs: a run turns to a page ("controls", "upNext" or "main" as the object).
    static let mariaDebugShowPage = Notification.Name("maria.debug.showPage")
    /// Screenshot runs: the routine shows its volume level as if the crown had turned.
    static let mariaDebugShowVolume = Notification.Name("maria.debug.showVolume")
}

extension WatchRunPage {
    static func debug(_ name: String?) -> WatchRunPage {
        switch name {
        case "controls": return .controls
        case "upNext": return .upNext
        case "time": return .time
        case "pulse": return .pulse
        default: return .main
        }
    }
}

enum WatchScreenshotMode {
    static var screen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-MariaScreenshot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Always-On: the wrist is down.
    static var dimmed: Bool { UserDefaults.standard.bool(forKey: "MariaDimmed") }

    /// The page a shot turns to, if any.
    static var page: String? { UserDefaults.standard.string(forKey: "MariaPage") }
}

/// The screen a screenshot run asked for, in place of the normal root.
struct WatchScreenshotView: View {
    let screen: String
    @Environment(\.modelContext) private var context
    @State private var session: WatchSessionModel?
    @State private var routine: WatchRoutineModel?
    @State private var prepared = false

    var body: some View {
        content
            .environment(\.isLuminanceReduced, WatchScreenshotMode.dimmed)
            .task { await prepare() }
    }

    /// Runs are shown the way the app shows them (in place of the home screen, in a navigation stack), so the shots
    /// show the same top bar as the watch: the time.
    @ViewBuilder
    private var content: some View {
        if screen == "breathe-setup" {
            NavigationStack {
                WatchBreatheSetup(preset: BreathPattern.presets[0]) { _ in }
            }
        } else if let routine {
            NavigationStack { WatchRoutineView(model: routine) {} }
        } else if let session {
            NavigationStack { WatchSessionView(model: session, onClose: {}, onAgain: {}) }
        } else if prepared && !Self.runScreens.contains(screen) {
            home
        } else {
            Color.black
        }
    }

    /// The home screen on one of its pages, or a screen it pushes.
    @ViewBuilder
    private var home: some View {
        switch screen {
        case "home-breathe": WatchRootView(startPage: .breathe)
        case "home-prayers": WatchRootView(startPage: .prayers)
        case "home-practices": WatchRootView(startPage: .practices)
        case "home-today": WatchRootView(startPage: .today)
        case "today-empty":
            // The Today page before the first session: Maria's line in place of the last sessions, no zero counters.
            NavigationStack {
                TabView {
                    WatchTodayPage(snapshot: WatchHomeSnapshot(), goal: 15, recent: [])
                        .containerBackground(Tone.background.gradient, for: .tabView)
                }
                .tabViewStyle(.verticalPage)
            }
        case "settings": WatchRootView(startRoute: .settings)
        case "theater-help": WatchRootView(startRoute: .theaterHelp)
        case "incantation-help":
            WatchRootView(startPage: .prayers, startRoute: RoutineStore.shared.incantations.first.map { WatchRoute.incantationHelp($0.id) })
        default: WatchRootView()
        }
    }

    private static let runScreens: Set<String> = [
        "session", "session-breath", "session-summary", "session-controls", "routine-start", "routine-plank",
        "routine-wimhof", "routine-prayer", "routine-summary", "prayer-run", "incantation-run", "routine-end-confirm",
        "routine-controls", "routine-sequence", "routine-check", "routine-shower", "routine-shower-final", "routine-done",
        "routine-undo", "routine-back", "routine-breathing-run", "routine-volume", "routine-wrapup", "routine-plank-over",
    ]

    private var morning: WatchRoutineModel {
        WatchRoutineModel(routine: RoutineStore.shared.resolved(RoutineStore.shared.morning), context: context)
    }

    @MainActor
    private func prepare() async {
        guard !prepared else { return }
        if ProcessInfo.processInfo.arguments.contains("-MariaDemoData") {
            LibraryService.seedIfNeeded(context)
            ScreenshotDemo.insertLogs(context)
            ScreenshotDemo.fillRoutine()
            ScreenshotDemo.fillPrayers()
            ScreenshotDemo.fillIncantations()
            ScreenshotDemo.insertPrayerLogs(context)
        }
        prepared = true
        switch screen {
        case "session":
            if let spec = WatchLibrary.builtIn("ultra-rest-short") {
                let model = WatchSessionModel(spec: spec, practice: nil, context: context)
                session = model
                // The simulator measures nothing: a pulse that has settled a little (the pulse page).
                model.debugPulse(first: 74, now: 66)
            }
        case "session-breath":
            let spec = WatchBreatheSetup.spec(for: BreathPattern.presets[0], cycles: 6)
            let model = WatchSessionModel(spec: spec, practice: nil, context: context, cueCycles: Int.max)
            session = model
            model.debugPulse(first: 74, now: 66)
        case "session-controls":
            if let spec = WatchLibrary.builtIn("ultra-rest-short") {
                session = WatchSessionModel(spec: spec, practice: nil, context: context)
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                NotificationCenter.default.post(name: .mariaDebugShowPage, object: "controls")
            }
        case "session-summary":
            let spec = WatchBreatheSetup.spec(for: BreathPattern.presets[0], cycles: 6)
            let model = WatchSessionModel(spec: spec, practice: nil, context: context)
            session = model
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            model.debugFinish(after: 312)
        case "routine-start":
            routine = morning
        case "routine-plank", "routine-wimhof", "routine-prayer", "routine-summary", "routine-check":
            let model = morning
            routine = model
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            switch screen {
            case "routine-plank":
                model.debugJump(to: "plank", running: true, elapsed: 95)
                model.debugPulse(first: 64, now: 92)
            case "routine-wimhof": model.debugJump(to: "breathing", running: false)
            case "routine-prayer": model.debugJump(to: "prayer", running: true, elapsed: 4)
            case "routine-check": model.debugJump(to: "water", running: true, elapsed: 7)
            default: model.debugShowSummary()
            }
        case "routine-controls", "routine-sequence":
            let model = morning
            routine = model
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            model.debugJump(to: "plank", running: true, elapsed: 40)
            try? await Task.sleep(nanoseconds: 500_000_000)
            NotificationCenter.default.post(name: .mariaDebugShowPage, object: screen == "routine-controls" ? "controls" : "upNext")
        case "routine-end-confirm":
            let model = morning
            routine = model
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            model.debugJump(to: "plank", running: true, elapsed: 40)
            try? await Task.sleep(nanoseconds: 500_000_000)
            NotificationCenter.default.post(name: .mariaDebugAskToEnd, object: nil)
        case "routine-shower", "routine-shower-final", "routine-done", "routine-undo", "routine-back",
             "routine-breathing-run", "routine-wrapup", "routine-plank-over":
            let model = morning
            routine = model
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            switch screen {
            // The cold shower with 1:15 to go – and in its last seconds (the frame flares in, the look turns warm).
            case "routine-shower": model.debugTimer("cold-shower", goal: 120, left: 75)
            case "routine-shower-final": model.debugTimer("cold-shower", goal: 120, left: 9)
            // Water ticked off: the done moment, then the next step with "Undo" at the top.
            case "routine-done": model.debugFinish("water", after: 70, moment: true)
            case "routine-undo": model.debugFinish("water", after: 70, moment: false)
            // Back at the plank after going on: its time paused on the clock, Resume or Restart.
            case "routine-back": model.debugReturn(to: "plank", after: 95)
            case "routine-breathing-run": model.debugJump(to: "breathing", running: true, elapsed: 20)
            // The plank 30 s past a 3-minute goal: the frame full, the second lap begun, the record ahead on it.
            case "routine-plank-over": model.debugTimer("plank", goal: 180, left: -30)
            // The last step done by a tap: a few seconds to take it back before the summary.
            default: model.debugWrapUp()
            }
        case "routine-volume":
            if let prayer = RoutineStore.shared.prayers.first {
                let model = WatchRoutineModel(routine: RoutineStore.shared.resolved(prayer), context: context, autoBegin: true)
                routine = model
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if let step = prayer.prayerStep { model.debugJump(to: step.id, running: true, elapsed: 4) }
                try? await Task.sleep(nanoseconds: 500_000_000)
                NotificationCenter.default.post(name: .mariaDebugShowVolume, object: nil)
            }
        case "incantation-run":
            if let incantation = RoutineStore.shared.incantations.first {
                let model = WatchRoutineModel(routine: incantation, context: context, autoBegin: true)
                routine = model
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if let step = incantation.audioStep { model.debugJump(to: step.id, running: true, elapsed: 12) }
            }
        case "prayer-run":
            if let prayer = RoutineStore.shared.prayers.first {
                let model = WatchRoutineModel(routine: RoutineStore.shared.resolved(prayer), context: context, autoBegin: true)
                routine = model
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if let step = prayer.prayerStep { model.debugJump(to: step.id, running: true, elapsed: 4) }
            }
        default:
            break
        }
        if let page = WatchScreenshotMode.page {
            try? await Task.sleep(nanoseconds: 700_000_000)
            NotificationCenter.default.post(name: .mariaDebugShowPage, object: page)
        }
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        ScreenshotDemo.signalReady(screen)
    }
}
#endif
