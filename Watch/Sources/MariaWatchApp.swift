import SwiftUI
import SwiftData
import WatchKit
import HealthKit
import MariaCore

@main
struct MariaWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    private let container: ModelContainer

    init() {
        LanguageSync.apply()
        SyncMonitor.shared.start()
        container = MariaStore.shared
        WatchAudio.warmUp()
        WatchBridge.shared.activate()
        // Tapping the iPhone's routine reminder on the watch opens the morning routine.
        WatchNotifications.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            root
                .fontDesign(.rounded)
                .environment(\.locale, AppLanguage.current.locale)
        }
        .modelContainer(container)
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        if let screen = WatchScreenshotMode.screen {
            WatchScreenshotView(screen: screen)
        } else {
            WatchRootView()
        }
        #else
        WatchRootView()
        #endif
    }
}

/// If Maria quit during a session while measuring the pulse, watchOS relaunches it with the workout session still
/// running. The session it belonged to is gone, so end that workout and drop it – otherwise it would keep the heart
/// rate sensor (and the workout indicator) running with nothing reading it.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    private let healthStore = HKHealthStore()

    func handleActiveWorkoutRecovery() {
        healthStore.recoverActiveWorkoutSession { session, error in
            if let error { print("[Maria] Workout recovery failed: \(error)") }
            guard let session else { return }
            let builder = session.associatedWorkoutBuilder()
            session.end()
            builder.endCollection(withEnd: Date()) { _, _ in
                builder.discardWorkout()
            }
        }
    }
}

/// Built-in practices straight from the seed – available even before iCloud has synced.
enum WatchLibrary {
    private static var cache: (language: AppLanguage, practices: [PracticeSpec])?

    /// The built-in library in the iPhone's language.
    static var builtIns: [PracticeSpec] {
        let language = AppLanguage.current
        if let cache, cache.language == language { return cache.practices }
        let practices = SeedLibrary.bundle(for: language).practices
        cache = (language, practices)
        return practices
    }

    static func builtIn(_ id: String) -> PracticeSpec? {
        builtIns.first { $0.id == id }
    }
}
