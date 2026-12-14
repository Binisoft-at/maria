#if DEBUG
import SwiftUI
import SwiftData
import MariaCore

/// Debug-only hooks for `scripts/ci/watch-screenshots.sh`: `-MariaScreenshot <screen>` opens a watch screen,
/// `-MariaDemoData` fills the journal, the routine and the prayer list with made-up sample data.
/// Never part of TestFlight builds.
enum WatchScreenshotMode {
    static var screen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-MariaScreenshot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

/// The screen a screenshot run asked for, in place of the normal root.
struct WatchScreenshotView: View {
    let screen: String
    @Environment(\.modelContext) private var context
    @State private var session: WatchSessionModel?
    @State private var routine: WatchRoutineModel?
    @State private var prepared = false

    var body: some View {
        Group {
            if let session {
                WatchSessionView(model: session, onClose: {}, onAgain: {})
            } else if let routine {
                WatchRoutineView(model: routine) {}
            } else if screen == "breathe-setup" {
                NavigationStack {
                    WatchBreatheSetup(preset: BreathPattern.presets[0]) { _ in }
                }
            } else if prepared {
                WatchRootView()
            } else {
                Color.black
            }
        }
        .task { await prepare() }
    }

    @MainActor
    private func prepare() async {
        guard !prepared else { return }
        if ProcessInfo.processInfo.arguments.contains("-MariaDemoData") {
            LibraryService.seedIfNeeded(context)
            ScreenshotDemo.insertLogs(context)
            ScreenshotDemo.fillRoutine()
            ScreenshotDemo.fillPrayers()
        }
        prepared = true
        switch screen {
        case "session":
            if let spec = WatchLibrary.builtIn("ultra-rest-short") {
                session = WatchSessionModel(spec: spec, practice: nil, context: context)
            }
        case "session-breath":
            let spec = WatchBreatheSetup.spec(for: BreathPattern.presets[0], cycles: 6)
            session = WatchSessionModel(spec: spec, practice: nil, context: context, cueCycles: Int.max)
        case "session-summary":
            let spec = WatchBreatheSetup.spec(for: BreathPattern.presets[0], cycles: 6)
            let model = WatchSessionModel(spec: spec, practice: nil, context: context)
            session = model
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            model.debugFinish(after: 312)
        case "routine-start":
            routine = WatchRoutineModel(routine: RoutineStore.shared.resolved(RoutineStore.shared.morning), context: context)
        case "routine-plank", "routine-wimhof", "routine-prayer", "routine-summary":
            let model = WatchRoutineModel(routine: RoutineStore.shared.resolved(RoutineStore.shared.morning), context: context)
            routine = model
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            switch screen {
            case "routine-plank": model.debugJump(to: "plank", running: true, elapsed: 95)
            case "routine-wimhof": model.debugJump(to: "breathing", running: false)
            case "routine-prayer": model.debugJump(to: "prayer", running: true, elapsed: 4)
            default: model.debugShowSummary()
            }
        case "prayer-run":
            if let prayer = RoutineStore.shared.prayers.first {
                let model = WatchRoutineModel(routine: RoutineStore.shared.resolved(prayer), context: context)
                routine = model
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if let step = prayer.prayerStep { model.debugJump(to: step.id, running: true, elapsed: 4) }
            }
        default:
            break
        }
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        ScreenshotDemo.signalReady(screen)
    }
}
#endif
