import SwiftUI
import SwiftData
import MariaCore

@main
struct MariaWatchApp: App {
    private let container: ModelContainer

    init() {
        SyncMonitor.shared.start()
        container = MariaStore.shared
        WatchAudio.warmUp()
        WatchBridge.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .fontDesign(.rounded)
        }
        .modelContainer(container)
    }
}

/// Built-in practices straight from the seed – available even before iCloud has synced.
enum WatchLibrary {
    static let builtIns: [PracticeSpec] = MariaCSV.parse(SeedLibrary.csv).bundle.practices

    static func builtIn(_ id: String) -> PracticeSpec? {
        builtIns.first { $0.id == id }
    }
}
