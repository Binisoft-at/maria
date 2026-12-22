import Foundation
import SwiftData
import CoreData
import AppIntents
import CoreSpotlight
import MariaCore

/// Keeps Siri, Shortcuts and Spotlight in step with the library: the practices you can name to Siri ("Start Box
/// Breathing in Maria") and find in Spotlight, and the routine names Siri understands.
///
/// Refreshes a few seconds after launch and after changes (a save, an iCloud import, a routine edit) – debounced,
/// read off the main thread, and only when something Siri or Spotlight shows actually changed. Prayers and
/// incantations are answered to Siri on this device but never put into the Spotlight index.
@MainActor
final class SystemIntegration {
    static let shared = SystemIntegration()

    /// After launch: the first frames and the iCloud start come first.
    nonisolated static let launchDelay: TimeInterval = 4
    /// After a save or an import: one refresh for a whole burst of changes.
    nonisolated static let changeDelay: TimeInterval = 10

    private var container: ModelContainer?
    private var observers: [NSObjectProtocol] = []
    private var pending: Task<Void, Never>?
    private var running = false
    private var again = false
    /// What Siri and Spotlight got last (`nil` = nothing yet in this launch).
    private var lastSignature: Int?
    private var indexedIDs: Set<String>?

    /// Call once at launch with the app model and the app's real container (`MariaStore.shared`).
    static func start(app: AppModel, container: ModelContainer) {
        IntentBridge.connect(app)
        shared.start(container: container)
    }

    private func start(container: ModelContainer) {
        guard self.container == nil, IntentBridge.isRealRun else { return }
        self.container = container
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SystemIntegration.shared.schedule(after: SystemIntegration.changeDelay) }
        })
        observers.append(center.addObserver(forName: .mariaRoutineChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SystemIntegration.shared.schedule(after: 3) }
        })
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { return }
            MainActor.assumeIsolated { SystemIntegration.shared.schedule(after: SystemIntegration.changeDelay) }
        })
        // The voice clip folder is listed once in the background, not on the first tap that asks for a clip.
        Task.detached(priority: .utility) {
            _ = ClipIndex.shared.contains("")
        }
        schedule(after: Self.launchDelay)
    }

    /// Debounced: many changes in a row refresh once, `delay` after the last.
    func schedule(after delay: TimeInterval = SystemIntegration.changeDelay) {
        guard container != nil else { return }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            SystemIntegration.shared.pending = nil
            await SystemIntegration.shared.refresh()
        }
    }

    private func refresh() async {
        guard let container else { return }
        if running {
            again = true
            return
        }
        running = true
        defer {
            running = false
            if again {
                again = false
                schedule(after: 2)
            }
        }

        // Routine names (Siri's spoken values for "Start … with Maria") – small, read on the main actor.
        let store = RoutineStore.shared
        var routineNames = [store.morning.displayTitle]
        routineNames += store.prayers.map(\.displayTitle)
        routineNames += store.incantations.map(\.displayTitle)
        let language = AppLanguage.current.rawValue

        // The library on its own context, off the main thread.
        let entities = await Task.detached(priority: .utility) { () -> [PracticeEntity] in
            let context = ModelContext(container)
            let practices = (try? context.fetch(FetchDescriptor<Practice>())) ?? []
            var seen = Set<String>()
            return practices
                .filter { !$0.isArchived && !$0.externalID.isEmpty }
                .sorted { $0.createdAt < $1.createdAt }
                .filter { seen.insert($0.externalID).inserted }
                .map(PracticeEntity.init)
        }.value

        var hasher = Hasher()
        hasher.combine(language)
        hasher.combine(routineNames)
        for entity in entities {
            hasher.combine(entity.id)
            hasher.combine(entity.title)
            hasher.combine(entity.subtitle)
            hasher.combine(entity.symbol)
        }
        let signature = hasher.finalize()
        guard signature != lastSignature else { return }
        lastSignature = signature

        // Siri re-reads the practices and routines it understands by name.
        MariaShortcuts.updateAppShortcutParameters()

        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let ids = Set(entities.map(\.id))
        do {
            // Deleted or archived practices leave Spotlight. The first refresh of a launch starts from a clean
            // index (an earlier launch may have indexed practices that are gone now).
            if indexedIDs == nil || !(indexedIDs ?? []).isSubset(of: ids) {
                try await CSSearchableIndex.default().deleteAllSearchableItems()
            }
            if !entities.isEmpty {
                try await CSSearchableIndex.default().indexAppEntities(entities)
            }
            indexedIDs = ids
        } catch {
            print("[Maria] Spotlight index not updated: \(error)")
            lastSignature = nil
        }
    }
}
