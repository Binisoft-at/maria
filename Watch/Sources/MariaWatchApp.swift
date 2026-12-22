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
        // The complications read a small snapshot in the App Group, rebuilt after sessions and at midnight.
        WatchWidgetSnapshot.shared.start(container: container)
        // The iPhone's reminders on the watch: a tap starts the routine or the practice here.
        WatchNotifications.shared.configure()
        // The seed (about 130 KB of JSON) is parsed off the main thread, so the home screen never waits for it.
        Task.detached(priority: .utility) {
            WatchLibrary.prewarm()
            await MainActor.run {
                NotificationCenter.default.post(name: .mariaWatchLibraryReady, object: nil)
            }
        }
        // Siri and Shortcuts learn the prayers and favorites the phrases can name.
        WatchShortcuts.updateAppShortcutParameters()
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

extension Notification.Name {
    /// The built-in library has been parsed – the home screen's favorite breathing can use it now.
    static let mariaWatchLibraryReady = Notification.Name("maria.watch.libraryReady")
}

/// Built-in practices straight from the seed – available even before iCloud has synced. Parsed once (off the main
/// thread at launch); the lock keeps the prewarm and a first use on the main thread from parsing it twice.
enum WatchLibrary {
    private static let lock = NSLock()
    private static var cache: (language: AppLanguage, practices: [PracticeSpec])?

    /// The built-in library in the iPhone's language (parses the seed if it hasn't been yet).
    static var builtIns: [PracticeSpec] {
        let language = AppLanguage.current
        lock.lock()
        defer { lock.unlock() }
        if let cache, cache.language == language { return cache.practices }
        let practices = SeedLibrary.bundle(for: language).practices
        cache = (language, practices)
        return practices
    }

    /// The library if it is already parsed – never blocks (nil while the prewarm is still running).
    static var loaded: [PracticeSpec]? {
        guard lock.try() else { return nil }
        defer { lock.unlock() }
        guard let cache, cache.language == AppLanguage.current else { return nil }
        return cache.practices
    }

    /// Parses the seed now (call off the main thread).
    static func prewarm() {
        _ = builtIns
    }

    static func builtIn(_ id: String) -> PracticeSpec? {
        builtIns.first { $0.id == id }
    }
}
