#if !os(watchOS)
import SwiftUI
import SwiftData
import CoreData
import MariaCore
#if os(macOS)
import AppKit
import Security
#else
import UIKit
#endif

// Maria delivers facts to Thalia (Binisoft exchange, format v1 – docs/THALIA_EXCHANGE.md): one file per day in
// <App Group>/Maria/exchange/days, always complete, rebuilt from the synced store. Never on the watch, never
// from demo, screenshot, preview or in-memory stores, never values from Apple Health. Errors only go to the log.

/// Paths, catalog, the Darwin notification and the Mac entitlement check.
enum ThaliaExchange {
    static let appName = MariaExchange.appName
    static let source = MariaExchange.source

    /// <Group>/Maria – nil without the App Group (unsigned build) and on the Mac without the entitlement.
    /// Off the main thread.
    static func appFolder() -> URL? {
        #if os(macOS)
        guard hasAppGroupEntitlement() else { return nil }
        #endif
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: BinisoftExchange.appGroup) else {
            return nil
        }
        return root.appendingPathComponent(appName, isDirectory: true)
    }

    /// Thalia's catalog; nil while Thalia hasn't written it on this device. Read only, tolerantly.
    static func catalog() -> ExchangeCatalog? {
        guard let folder = appFolder() else { return nil }
        let thalia = folder.deletingLastPathComponent().appendingPathComponent("Thalia", isDirectory: true)
        let url = BinisoftExchange.exchangeFolder(appFolder: thalia).appendingPathComponent(BinisoftExchange.catalogFileName)
        guard let data = try? Data(contentsOf: url), case .success(let catalog) = ExchangeReader.catalog(data) else { return nil }
        return catalog
    }

    /// After writing: Thalia may look right away.
    static func postChanged() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(BinisoftExchange.changedNotification as CFString), nil, nil, true)
    }

    #if os(macOS)
    /// Does the signed app have the group? Without it macOS may ask about other apps' data. Off the main thread.
    static func hasAppGroupEntitlement() -> Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil)
        return (value as? [String])?.contains(BinisoftExchange.appGroup) ?? false
    }
    #endif

    /// Builds and writes everything; returns when something was written. Off the main thread.
    static func write(sessions: [MariaExchangeSession], deliver: Bool, appVersion: String) -> Date? {
        guard let folder = appFolder() else { return nil }
        let now = Date()
        var changed = false
        do {
            let facts = deliver ? MariaExchange.facts(from: sessions) : [:]
            changed = try ThaliaExchangeWriter.sync(facts, source: source, appFolder: folder, today: ExchangeDate.day(now), now: now)
            if deliver, try ThaliaExchangeWriter.writeSource(MariaExchange.sourceInfo(appVersion: appVersion, now: now), appFolder: folder) {
                changed = true
            }
        } catch {
            print("[Maria] Thalia exchange: \(error)")
        }
        if changed { postChanged() }
        return changed ? now : nil
    }
}

/// "An Thalia liefern" – synced through iCloud key-value storage (no schema change, not UserDefaults), on by default.
enum ThaliaSettings {
    static let deliverKey = "thalia.deliver"
    static let lastWrittenKey = "thalia.lastWritten"

    /// Screenshot runs are unsigned (no iCloud entitlements) – they keep the switch locally.
    private static var usesLocalStore: Bool { MariaStore.isScreenshotRun }

    static var deliver: Bool {
        get {
            let value = usesLocalStore ? UserDefaults.standard.object(forKey: deliverKey) : NSUbiquitousKeyValueStore.default.object(forKey: deliverKey)
            return (value as? Bool) ?? true
        }
        set {
            if usesLocalStore {
                UserDefaults.standard.set(newValue, forKey: deliverKey)
            } else {
                NSUbiquitousKeyValueStore.default.set(newValue, forKey: deliverKey)
                NSUbiquitousKeyValueStore.default.synchronize()
            }
        }
    }
}

/// Keeps <Group>/Maria/exchange in step: after own saves, after the own CloudKit import, in the foreground,
/// at the day change and when the switch changes – debounced (about 2 s), written off the main thread.
@MainActor
@Observable
final class ThaliaSync {
    static let shared = ThaliaSync()

    /// When this device last wrote a file (device-local).
    private(set) var lastWritten: Date? = UserDefaults.standard.object(forKey: ThaliaSettings.lastWrittenKey) as? Date

    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false

    /// Only the real app: no screenshot or demo run, no SwiftUI preview.
    static var isAllowed: Bool {
        let process = ProcessInfo.processInfo
        if MariaStore.isScreenshotRun { return false }
        if process.arguments.contains("-MariaDemoData") { return false }
        if process.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return false }
        return true
    }

    /// Call once with the app's real container (`MariaStore.shared`).
    func start(container: ModelContainer) {
        guard self.container == nil, Self.isAllowed else { return }
        self.container = container
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ object: Any? = nil) {
            observers.append(center.addObserver(forName: name, object: object, queue: .main) { _ in
                MainActor.assumeIsolated { ThaliaSync.shared.schedule() }
            })
        }
        on(ModelContext.didSave)
        on(.NSCalendarDayChanged)
        on(NSUbiquitousKeyValueStore.didChangeExternallyNotification, NSUbiquitousKeyValueStore.default)
        #if os(macOS)
        on(NSApplication.didBecomeActiveNotification)
        #else
        on(UIApplication.didBecomeActiveNotification)
        #endif
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { return }
            MainActor.assumeIsolated { ThaliaSync.shared.schedule() }
        })
        NSUbiquitousKeyValueStore.default.synchronize()
        schedule()
    }

    /// Debounced: many saves in a row write once, about 2 s after the last.
    func schedule() {
        guard container != nil else { return }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await ThaliaSync.shared.run()
        }
    }

    private func run() async {
        guard let container, MariaStore.isSyncing else { return }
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
        let deliver = ThaliaSettings.deliver
        var sessions: [MariaExchangeSession] = []
        if deliver {
            let context = ModelContext(container)
            // A fresh install shows an empty store until the first iCloud download – never empty Thalia's days then.
            let total = (try? context.fetchCount(FetchDescriptor<SessionLog>())) ?? 0
            if total == 0 && SyncMonitor.shared.importCount == 0 { return }
            let calendar = Calendar.current
            let cutoff = calendar.date(byAdding: .day, value: -(BinisoftExchange.keepDays + 1), to: calendar.startOfDay(for: Date())) ?? .distantPast
            let descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate { $0.startedAt >= cutoff })
            let logs = (try? context.fetch(descriptor)) ?? []
            sessions = logs.map {
                MariaExchangeSession(uuid: $0.uuid.uuidString, startedAt: $0.startedAt, durationSeconds: $0.durationSeconds,
                                     kindRaw: $0.kindRaw, title: $0.title, completed: $0.completed, sourceRaw: $0.sourceRaw)
            }
        }
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
        let snapshot = sessions
        let written = await Task.detached(priority: .utility) {
            ThaliaExchange.write(sessions: snapshot, deliver: deliver, appVersion: version)
        }.value
        if let written {
            lastWritten = written
            UserDefaults.standard.set(written, forKey: ThaliaSettings.lastWrittenKey)
        }
    }
}

/// Settings → Thalia.
struct ThaliaSettingsSection: View {
    @State private var deliver = ThaliaSettings.deliver

    var body: some View {
        Section {
            Toggle(tr("Deliver to Thalia", "An Thalia liefern"), isOn: $deliver)
            LabeledContent(tr("Last written", "Zuletzt geschrieben"), value: lastWrittenText)
        } header: {
            Text(verbatim: "Thalia")
        } footer: {
            Text(verbatim: tr("Thalia picks up the values as soon as Thalia is opened on this device.",
                              "Thalia übernimmt die Werte, sobald Thalia auf diesem Gerät geöffnet wird."))
        }
        .onChange(of: deliver) { _, on in
            guard on != ThaliaSettings.deliver else { return }
            ThaliaSettings.deliver = on
            ThaliaSync.shared.schedule()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
            .receive(on: RunLoop.main)) { _ in
            deliver = ThaliaSettings.deliver
        }
    }

    private var lastWrittenText: String {
        guard let date = ThaliaSync.shared.lastWritten else { return tr("Not yet", "Noch nicht") }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
#endif
