import SwiftUI
import SwiftData
import MariaCore

@main
struct MariaWatchApp: App {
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
            WatchRootView()
                .fontDesign(.rounded)
                .environment(\.locale, AppLanguage.current.locale)
        }
        .modelContainer(container)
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
