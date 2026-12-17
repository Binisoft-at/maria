#if os(iOS)
import AppIntents
import Foundation

// The Controls' actions (Control Center, Lock Screen, Action button). Compiled into the widget extension and the
// app: the system shows the control from the extension, opens the app and runs `perform()` there – the extension's
// copy does nothing (MARIA_EXTENSION). The app hands the route to RootView like the Siri intents do.
// Not in Shortcuts: `StartRoutineIntent` and `BreatheIntent` are the ones for that.

/// Opens the morning routine – or Today once it's done today, so a press never restarts a finished morning.
struct OpenMorningRoutineIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Morning Routine"
    static let openAppWhenRun: Bool = true
    static let isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !MARIA_EXTENSION
        let done = WidgetSnapshotStore.read()?.morningDone(on: Date()) ?? false
        PendingLaunch.route = done ? "today" : "routine"
        NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
        #endif
        return .result()
    }
}

/// Opens Maria's breathing.
struct OpenBreatheIntent: AppIntent {
    static let title: LocalizedStringResource = "Breathe"
    static let openAppWhenRun: Bool = true
    static let isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !MARIA_EXTENSION
        PendingLaunch.route = "breathe"
        NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
        #endif
        return .result()
    }
}
#endif
