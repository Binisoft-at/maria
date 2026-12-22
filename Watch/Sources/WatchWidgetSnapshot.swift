import Foundation
import SwiftData
import CoreData
import WatchKit
import WidgetKit
import MariaCore

/// What the watch's snapshot needs from the main actor (the routines the iPhone sent, two settings).
struct WatchWidgetInput: Sendable {
    var morning: Routine?
    var prayers: [Routine]
    var incantations: [Routine]
    var goalMinutes: Int
    var language: String
    /// Nothing downloaded from iCloud yet: an empty journal may only mean "not synced yet".
    var awaitingFirstImport: Bool
}

/// Keeps the complications' snapshot (shared keychain group) in step on the watch: built from the watch's own journal and the
/// routines the iPhone sent, merged with the iPhone's snapshot (it often knows first – a routine logged there
/// reaches this store only with CloudKit). Debounced, built off the main thread; timelines reload only on change.
@MainActor
final class WatchWidgetSnapshot {
    static let shared = WatchWidgetSnapshot()

    /// How long the iPhone's snapshot counts; after that the watch's own journal stands alone.
    nonisolated static let phoneValidity: TimeInterval = 36 * 3600
    /// The watch's daily goal (Settings on the watch, `@AppStorage` there).
    nonisolated static let goalKey = "watch.goal"

    private var container: ModelContainer?
    private var observers: [NSObjectProtocol] = []
    private var pending: Task<Void, Never>?
    private var running = false
    private var again = false
    private var settings = ""

    private init() {}

    /// Only the real app: no screenshot or demo run, no SwiftUI preview.
    static var isAllowed: Bool {
        let process = ProcessInfo.processInfo
        if MariaStore.isScreenshotRun { return false }
        if process.arguments.contains("-MariaDemoData") { return false }
        if process.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return false }
        return true
    }

    /// Call once with the watch's container (`MariaStore.shared`).
    func start(container: ModelContainer) {
        guard self.container == nil, Self.isAllowed, WidgetSnapshotStore.isAvailable else { return }
        self.container = container
        settings = Self.settingsKey
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, delay: Double = 1.5) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { WatchWidgetSnapshot.shared.schedule(after: delay) }
            })
        }
        on(ModelContext.didSave)
        on(.mariaRoutineChanged)
        on(.NSCalendarDayChanged, delay: 0.3)
        on(WKApplication.didBecomeActiveNotification)
        on(WKApplication.didEnterBackgroundNotification, delay: 0)
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WatchWidgetSnapshot.shared.settingsMayHaveChanged() }
        })
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil, event.succeeded else { return }
            MainActor.assumeIsolated { WatchWidgetSnapshot.shared.schedule() }
        })
        schedule(after: 0.5)
    }

    /// Debounced: many saves in a row write once.
    func schedule(after delay: Double = 1.5) {
        guard container != nil else { return }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await WatchWidgetSnapshot.shared.run()
        }
    }

    private static var goalMinutes: Int {
        let value = UserDefaults.standard.integer(forKey: goalKey)
        return value > 0 ? value : 15
    }

    private static var settingsKey: String {
        "\(goalMinutes)|\(AppLanguage.current.rawValue)"
    }

    private func settingsMayHaveChanged() {
        let key = Self.settingsKey
        guard key != settings else { return }
        settings = key
        schedule(after: 0.5)
    }

    private func run() async {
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
                schedule()
            }
        }
        let input = Self.input()
        let wrote = await Task.detached(priority: .utility) { () -> Bool in
            let context = ModelContext(container)
            guard var snapshot = WatchWidgetSnapshot.makeSnapshot(context: context, input: input, now: Date()) else { return false }
            if let phone = WidgetSnapshotStore.read(WidgetSnapshotStore.phoneFileName),
               Date().timeIntervalSince(phone.writtenAt) < WatchWidgetSnapshot.phoneValidity {
                snapshot = snapshot.merged(withPhone: phone)
            }
            return WidgetSnapshotStore.write(snapshot)
        }.value
        if wrote { WidgetCenter.shared.reloadAllTimelines() }
    }

    private static func input() -> WatchWidgetInput {
        let store = RoutineStore.shared
        return WatchWidgetInput(morning: store.resolved(store.morning), prayers: store.prayers, incantations: store.incantations,
                                goalMinutes: goalMinutes, language: AppLanguage.current.rawValue,
                                awaitingFirstImport: MariaStore.isSyncing && SyncMonitor.shared.importCount == 0)
    }

    /// The watch's own snapshot (any thread, with a context of that thread); nil keeps the one written before while
    /// the journal is still empty before the first iCloud download.
    nonisolated static func makeSnapshot(context: ModelContext, input: WatchWidgetInput, now: Date = Date()) -> WidgetSnapshot? {
        let logs = (try? context.fetch(FetchDescriptor<SessionLog>())) ?? []
        if logs.isEmpty, input.awaitingFirstImport, WidgetSnapshotStore.read() != nil { return nil }
        let facts = logs.map {
            WidgetLogFact(startedAt: $0.startedAt, seconds: $0.durationSeconds, externalID: $0.practiceExternalID,
                          completed: $0.completed, title: $0.title, kindRaw: $0.kindRaw)
        }
        return WidgetSnapshotBuilder.build(logs: facts, morning: input.morning, prayers: input.prayers, incantations: input.incantations,
                                           goalMinutes: input.goalMinutes, language: input.language, now: now,
                                           lastPractice: { WatchWidgetSnapshot.lastPractice($0, in: context) })
    }

    nonisolated private static func lastPractice(_ log: WidgetLogFact, in context: ModelContext) -> WidgetSnapshot.LastPractice? {
        let id = log.externalID
        guard !id.isEmpty else { return nil }
        var descriptor = FetchDescriptor<Practice>(predicate: #Predicate { $0.externalID == id })
        descriptor.fetchLimit = 1
        guard let practice = (try? context.fetch(descriptor))?.first else { return nil }
        let title = practice.title.isEmpty ? log.title : practice.title
        return WidgetSnapshot.LastPractice(id: id, title: title, symbol: practice.symbol, palette: practice.paletteRaw,
                                           seconds: log.seconds > 0 ? log.seconds : practice.durationSeconds)
    }

    // MARK: From the iPhone

    /// WatchConnectivity user info from the iPhone (`WidgetSnapshotStore.userInfoKey`); any thread. Kept for the
    /// next rebuild and merged into what the complications show right away – also when the app only woke in the
    /// background for this.
    nonisolated static func receivePhoneSnapshot(_ userInfo: [String: Any]) {
        guard let data = userInfo[WidgetSnapshotStore.userInfoKey] as? Data,
              let phone = WidgetSnapshotStore.decode(data) else { return }
        WidgetSnapshotStore.write(phone, to: WidgetSnapshotStore.phoneFileName)
        let shown = WidgetSnapshotStore.read() ?? phone
        let wrote = WidgetSnapshotStore.write(shown.merged(withPhone: phone))
        Task { @MainActor in
            if wrote { WidgetCenter.shared.reloadAllTimelines() }
            WatchWidgetSnapshot.shared.schedule(after: 1)
        }
    }
}
