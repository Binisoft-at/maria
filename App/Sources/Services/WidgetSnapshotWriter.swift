#if os(iOS)
import Foundation
import SwiftData
import CoreData
import UIKit
import WidgetKit
import WatchConnectivity
import MariaCore

/// What the snapshot needs from the main actor: the routines (RoutineStore) and two settings.
struct WidgetSnapshotInput: Sendable {
    var morning: Routine?
    var prayers: [Routine]
    var incantations: [Routine]
    var goalMinutes: Int
    var language: String
    /// Nothing downloaded from iCloud yet: an empty journal may only mean "not synced yet".
    var awaitingFirstImport: Bool
}

/// Keeps the widgets' snapshot (shared keychain group) in step with the journal and the routines: after own saves, after the
/// CloudKit import, when a routine, the goal or the language changes, at the day change and in the foreground –
/// debounced, built off the main thread. Timelines reload only when the content changed; the watch gets the snapshot
/// when something its complications show changed (`watchDigest`).
@MainActor
final class WidgetSnapshotWriter {
    static let shared = WidgetSnapshotWriter()

    private static let watchDigestKey = "widgets.watchDigest"

    private var container: ModelContainer?
    private var observers: [NSObjectProtocol] = []
    private var pending: Task<Void, Never>?
    private var running = false
    private var again = false
    private var settings = ""
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private init() {}

    /// Only the real app: no screenshot or demo run, no SwiftUI preview (the same rule as the Thalia exchange).
    static var isAllowed: Bool {
        let process = ProcessInfo.processInfo
        if MariaStore.isScreenshotRun { return false }
        if process.arguments.contains("-MariaDemoData") { return false }
        if process.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return false }
        return true
    }

    /// The daily goal in minutes (Settings; 15 when unset).
    static var goalMinutes: Int {
        let value = UserDefaults.standard.integer(forKey: Prefs.dailyGoalMinutes)
        return value > 0 ? value : 15
    }

    /// Call once with the app's real container (`MariaStore.shared`).
    func start(container: ModelContainer) {
        guard self.container == nil, Self.isAllowed, WidgetSnapshotStore.isAvailable else { return }
        self.container = container
        settings = Self.settingsKey
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ object: Any? = nil, delay: Double = 1.5) {
            observers.append(center.addObserver(forName: name, object: object, queue: .main) { _ in
                MainActor.assumeIsolated { WidgetSnapshotWriter.shared.schedule(after: delay) }
            })
        }
        on(ModelContext.didSave)
        on(.mariaRoutineChanged)
        on(.NSCalendarDayChanged, delay: 0.3)
        on(UIApplication.didBecomeActiveNotification)
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WidgetSnapshotWriter.shared.flushNow() }
        })
        // The goal or the language changed (Settings) – cheap to check, defaults change often.
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WidgetSnapshotWriter.shared.settingsMayHaveChanged() }
        })
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil, event.succeeded else { return }
            MainActor.assumeIsolated { WidgetSnapshotWriter.shared.schedule() }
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
            await WidgetSnapshotWriter.shared.run()
        }
    }

    /// Going to the background: write now (a session that just ended shows on the Lock Screen right away).
    func flushNow() {
        guard container != nil else { return }
        pending?.cancel()
        pending = nil
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "maria.widgets") {
                MainActor.assumeIsolated { WidgetSnapshotWriter.shared.endBackgroundTask() }
            }
        }
        Task { @MainActor in
            await WidgetSnapshotWriter.shared.run()
            WidgetSnapshotWriter.shared.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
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
        let built = await Task.detached(priority: .utility) { () -> (snapshot: WidgetSnapshot, wrote: Bool)? in
            let context = ModelContext(container)
            guard let snapshot = WidgetSnapshotWriter.makeSnapshot(context: context, input: input, now: Date()) else { return nil }
            return (snapshot: snapshot, wrote: WidgetSnapshotStore.write(snapshot))
        }.value
        guard let built else { return }
        if built.wrote { WidgetCenter.shared.reloadAllTimelines() }
        pushToWatch(built.snapshot)
    }

    /// The routines and settings, read on the main actor.
    static func input() -> WidgetSnapshotInput {
        let store = RoutineStore.shared
        return WidgetSnapshotInput(morning: store.resolved(store.morning), prayers: store.prayers, incantations: store.incantations,
                                   goalMinutes: goalMinutes, language: AppLanguage.current.rawValue,
                                   awaitingFirstImport: MariaStore.isSyncing && SyncMonitor.shared.importCount == 0)
    }

    /// Builds the snapshot from the store (any thread, with a context of that thread). nil: keep the one written
    /// before – the journal is still empty while the first iCloud download hasn't arrived.
    nonisolated static func makeSnapshot(context: ModelContext, input: WidgetSnapshotInput, now: Date = Date()) -> WidgetSnapshot? {
        let logs = (try? context.fetch(FetchDescriptor<SessionLog>())) ?? []
        if logs.isEmpty, input.awaitingFirstImport, WidgetSnapshotStore.read() != nil { return nil }
        let facts = logs.map {
            WidgetLogFact(startedAt: $0.startedAt, seconds: $0.durationSeconds, externalID: $0.practiceExternalID,
                          completed: $0.completed, title: $0.title, kindRaw: $0.kindRaw)
        }
        return WidgetSnapshotBuilder.build(logs: facts, morning: input.morning, prayers: input.prayers, incantations: input.incantations,
                                           goalMinutes: input.goalMinutes, language: input.language, now: now,
                                           lastPractice: { WidgetSnapshotWriter.lastPractice($0, in: context) })
    }

    /// The library practice behind a journal entry (symbol and colours of the practice).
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

    // MARK: Watch

    /// The complications read what the watch app writes; the iPhone sends its snapshot along, because a routine
    /// logged here reaches the watch's store only with CloudKit. Only when something they show changed, the newest
    /// replaces any still waiting – as a complication update while one is on the face (daily budget), else in the
    /// background queue.
    private func pushToWatch(_ snapshot: WidgetSnapshot) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let digest = snapshot.watchDigest
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.watchDigestKey) != digest, let data = WidgetSnapshotStore.encode(snapshot) else { return }
        for transfer in session.outstandingUserInfoTransfers where transfer.userInfo[WidgetSnapshotStore.userInfoKey] != nil {
            transfer.cancel()
        }
        let info: [String: Any] = [WidgetSnapshotStore.userInfoKey: data]
        if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0 {
            session.transferCurrentComplicationUserInfo(info)
        } else {
            session.transferUserInfo(info)
        }
        defaults.set(digest, forKey: Self.watchDigestKey)
    }
}
#endif
