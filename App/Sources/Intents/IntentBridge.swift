import Foundation
import SwiftData
import MariaCore

/// Between App Intents (Siri, Shortcuts, Spotlight, the Action button, notifications, alarms) and the running app.
///
/// Intents that open the app hand their wish over through `PendingLaunch` – RootView picks it up as soon as it has
/// started (also on a cold launch). Intents that work without opening the app (log a mood, minutes today, a focus
/// block) use the app model directly, which `SystemIntegration.start` connects at launch.
@MainActor
enum IntentBridge {
    /// The app's model – set at launch, nil only in a process without the app UI (never normally).
    private(set) static weak var app: AppModel?

    /// Practice that should start right away (Siri "start …") instead of waiting on the ready screen – taken by
    /// `takeAutoBegin` within a minute.
    private static var autoBegin: (id: String, at: Date)?

    static func connect(_ app: AppModel) {
        self.app = app
    }

    // MARK: Opening the app

    /// Starts a practice (the ready screen, or right away with `autoBegin`).
    static func launch(practiceID: String, autoBegin: Bool = false) {
        self.autoBegin = autoBegin ? (id: practiceID, at: Date()) : nil
        PendingLaunch.practiceID = practiceID
        NotificationCenter.default.post(name: .mariaLaunchPractice, object: nil)
    }

    /// Opens a maria:// route ("breathe", "checkin", "routine", "routine/<id>", "focus", …).
    static func launch(route: String) {
        PendingLaunch.route = route
        NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
    }

    /// True once for the practice an intent asked to start right away (AppModel.startPractice calls this and
    /// then `player?.begin()`).
    static func takeAutoBegin(for practiceID: String) -> Bool {
        guard let wish = autoBegin else { return false }
        autoBegin = nil
        return wish.id == practiceID && Date().timeIntervalSince(wish.at) < 60
    }

    // MARK: Store access for intents

    /// The library as the app sees it (the main context).
    static var context: ModelContext { MariaStore.shared.mainContext }

    /// Demo, screenshot and preview runs never write to Spotlight, Siri or Health.
    static var isRealRun: Bool {
        let process = ProcessInfo.processInfo
        if MariaStore.isScreenshotRun { return false }
        if process.arguments.contains("-MariaDemoData") { return false }
        if process.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return false }
        return true
    }
}
