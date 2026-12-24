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

// Maria delivers facts to Thalia and Hera (Binisoft exchange, format v1 – docs/THALIA_EXCHANGE.md): one file per day
// in <App Group>/Maria/exchange/days, always complete, rebuilt from the synced store (sessions with minutes and the
// chosen moods) and the synced Mind and Soul numbers (`MindStore.scoresForExchange`, iCloud KVS). Never on the watch,
// never from demo, screenshot, preview or in-memory stores, never values from Apple Health, never notes, journal texts
// or chats. Errors only go to the log.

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
    static func write(sessions: [MariaExchangeSession], scores: [MariaExchangeScore] = [], deliver: Bool, appVersion: String) -> Date? {
        guard let folder = appFolder() else { return nil }
        let now = Date()
        var changed = false
        do {
            let facts = deliver ? MariaExchange.facts(from: sessions, scores: scores) : [:]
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

/// "Mit Thalia und Hera teilen" (once "An Thalia liefern") – synced through iCloud key-value storage (no schema change,
/// not UserDefaults), on by default. The key stays `thalia.deliver`.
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
/// at the day change and when the switch changes – debounced, read and written off the main thread.
/// Saves come in bursts (a mood tap, every pause in typing a note), so they wait `saveDelay`; everything else
/// `delay`.
@MainActor
@Observable
final class ThaliaSync {
    static let shared = ThaliaSync()

    /// When this device last wrote a file (device-local).
    private(set) var lastWritten: Date? = UserDefaults.standard.object(forKey: ThaliaSettings.lastWrittenKey) as? Date

    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var pendingDue: Date?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false

    /// Debounce for the foreground, the day change, imports and the switch.
    nonisolated static let delay: TimeInterval = 2
    /// Debounce after a save of this app: one write for a whole session end with mood and note.
    nonisolated static let saveDelay: TimeInterval = 10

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
        func on(_ name: Notification.Name, _ object: Any? = nil, after delay: TimeInterval = ThaliaSync.delay) {
            observers.append(center.addObserver(forName: name, object: object, queue: .main) { _ in
                MainActor.assumeIsolated { ThaliaSync.shared.schedule(after: delay) }
            })
        }
        on(ModelContext.didSave, after: Self.saveDelay)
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

    /// Debounced: many changes in a row write once, `delay` after the last. A sooner request (the app comes to the
    /// front) replaces a later one that is still waiting.
    func schedule(after delay: TimeInterval = ThaliaSync.delay) {
        guard container != nil else { return }
        let due = Date().addingTimeInterval(delay)
        // Already due sooner: keep that one.
        if let pendingDue, pending != nil, pendingDue < due { return }
        pending?.cancel()
        pendingDue = due
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            ThaliaSync.shared.pending = nil
            ThaliaSync.shared.pendingDue = nil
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
        let imports = SyncMonitor.shared.importCount
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
        // The finished Mind and Soul numbers per day – the same on every device (merged in iCloud KVS by MindStore),
        // read here on the main actor; plain values from here on.
        let scores: [MariaExchangeScore] = deliver ? MindStore.shared.scoresForExchange() : []
        // Hera's score file (HeraScoreSync): this device's reports with the merged numbers. Left alone until Mind has
        // worked out its scores once since the launch, so Hera's file isn't removed and rewritten at every start.
        let heraReady = !deliver || MindStore.shared.lastRefresh != nil
        let heraReports: [MindScoreReport] = deliver ? Self.heraReports(MindStore.shared.history, merged: scores) : []
        // The journal is read on its own context off the main thread (a fetch of a few hundred entries after every
        // save used to run on the main actor).
        let written = await Task.detached(priority: .utility) { () -> Date? in
            var sessions: [MariaExchangeSession] = []
            if deliver {
                let context = ModelContext(container)
                // A fresh install shows an empty store until the first iCloud download – never empty Thalia's days then.
                let total = (try? context.fetchCount(FetchDescriptor<SessionLog>())) ?? 0
                if total == 0 && imports == 0 { return nil }
                let calendar = Calendar.current
                let cutoff = calendar.date(byAdding: .day, value: -(BinisoftExchange.keepDays + 1), to: calendar.startOfDay(for: Date())) ?? .distantPast
                let descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate { $0.startedAt >= cutoff })
                let logs = (try? context.fetch(descriptor)) ?? []
                // Moods 1…5 as chosen (0 = none, left out by MariaExchange); the note is never read here.
                sessions = logs.map {
                    MariaExchangeSession(uuid: $0.uuid.uuidString, startedAt: $0.startedAt, durationSeconds: $0.durationSeconds,
                                         kindRaw: $0.kindRaw, title: $0.title, completed: $0.completed, sourceRaw: $0.sourceRaw,
                                         moodBefore: $0.moodBefore, moodAfter: $0.moodAfter)
                }
            }
            if heraReady {
                HeraScoreSync.write(reports: heraReports, deliver: deliver, appVersion: version)
            }
            return ThaliaExchange.write(sessions: sessions, scores: scores, deliver: deliver, appVersion: version)
        }.value
        if let written {
            lastWritten = written
            UserDefaults.standard.set(written, forKey: ThaliaSettings.lastWrittenKey)
        }
    }

    /// The reports with the numbers every device delivers (`scoresForExchange`); a day without them keeps its own.
    private static func heraReports(_ reports: [MindScoreReport], merged scores: [MariaExchangeScore]) -> [MindScoreReport] {
        let byDay = Dictionary(scores.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        return reports.map { report in
            guard let score = byDay[report.day] else { return report }
            var shared = report
            shared.mind.value = score.mind
            shared.soul.value = score.soul
            return shared
        }
    }
}

/// Settings → Data: the switch for Thalia and Hera, and what goes out.
struct ThaliaSettingsSection: View {
    @State private var deliver = ThaliaSettings.deliver

    var body: some View {
        Section {
            Toggle(tr("Share with Thalia and Hera", "Mit Thalia und Hera teilen"), isOn: $deliver)
            LabeledContent(tr("Last written", "Zuletzt geschrieben"), value: lastWrittenText)
        } header: {
            Text(verbatim: "Thalia & Hera")
        } footer: {
            Text(verbatim: tr("What goes out: each session with its title and minutes, your mood before and after when you chose one, and the daily Mind and Soul numbers. Never your notes, journal texts or chats. Thalia and Hera pick it up as soon as you open them on this device.",
                              "Das geht hinaus: jede Sitzung mit Titel und Minuten, deine Stimmung davor und danach, wenn du eine gewählt hast, und die täglichen Mind- und Soul-Werte. Nie deine Notizen, Tagebuchtexte oder Chats. Thalia und Hera übernehmen es, sobald du sie auf diesem Gerät öffnest."))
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
