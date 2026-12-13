import Foundation
import SwiftData
import Observation
import MariaCore

/// The routines (the morning routine first) – JSON, never in the CloudKit schema.
/// iPhone and Mac: UserDefaults, mirrored to the iCloud key-value store so both devices share it.
/// Apple Watch: the copy the iPhone sends over (WatchBridge) – the watch doesn't edit routines.
@MainActor
@Observable
final class RoutineStore {
    static let shared = RoutineStore()

    nonisolated static let morningKey = "routine.morning"
    /// Sent to the watch in the application context.
    nonisolated static let contextKey = "routine"

    private(set) var morning: Routine

    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.morningKey), let routine = Routine.decode(data) {
            morning = routine
        } else {
            morning = Routine.morning
        }
        #if !os(watchOS)
        guard Self.usesCloud else { return }
        // A newer copy from the other device wins.
        if let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.morningKey), let routine = Routine.decode(data) {
            morning = routine
            UserDefaults.standard.set(data, forKey: Self.morningKey)
        }
        observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                          object: NSUbiquitousKeyValueStore.default, queue: .main) { _ in
            MainActor.assumeIsolated { RoutineStore.shared.reloadFromCloud() }
        }
        #endif
    }

    /// Screenshot runs have no entitlements – stay local there.
    private static var usesCloud: Bool { !MariaStore.isScreenshotRun }

    func save(_ routine: Routine) {
        guard routine != morning || UserDefaults.standard.data(forKey: Self.morningKey) == nil else { return }
        morning = routine
        guard let data = routine.encoded() else { return }
        UserDefaults.standard.set(data, forKey: Self.morningKey)
        #if !os(watchOS)
        if Self.usesCloud {
            NSUbiquitousKeyValueStore.default.set(data, forKey: Self.morningKey)
            NSUbiquitousKeyValueStore.default.synchronize()
        }
        #endif
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
        #if os(iOS)
        WatchBridge.shared.syncRoutine()
        #endif
    }

    /// Back to the built-in morning routine (your audio files stay on the device).
    func reset() {
        var fresh = Routine.morning
        fresh.reminder = morning.reminder
        save(fresh)
    }

    /// The routine as JSON for the watch.
    var contextData: Data? { morning.encoded() }

    /// The watch got a routine from the iPhone.
    func apply(_ data: Data) {
        guard let routine = Routine.decode(data), routine != morning else { return }
        morning = routine
        UserDefaults.standard.set(data, forKey: Self.morningKey)
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
    }

    #if !os(watchOS)
    private func reloadFromCloud() {
        guard let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.morningKey),
              let routine = Routine.decode(data), routine != morning else { return }
        morning = routine
        UserDefaults.standard.set(data, forKey: Self.morningKey)
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
        #if os(iOS)
        WatchBridge.shared.syncRoutine()
        #endif
    }
    #endif
}

extension Notification.Name {
    /// The routine was edited here, on another device or came from the iPhone.
    static let mariaRoutineChanged = Notification.Name("maria.routineChanged")
}

/// Audio files for routines (incantations, own music) – on this device only, the iPhone sends them to the watch.
enum RoutineAudio {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("RoutineAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    static func exists(_ name: String) -> Bool {
        !name.isEmpty && FileManager.default.fileExists(atPath: url(name).path)
    }

    /// A safe file name: no folders, no hidden files.
    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.hasPrefix(".")
    }

    /// Copies a picked file in and returns its new name ("<uuid>.<ext>").
    static func importFile(from source: URL) throws -> String {
        let ext = source.pathExtension.isEmpty ? "m4a" : source.pathExtension.lowercased()
        let name = UUID().uuidString + "." + ext
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        try FileManager.default.copyItem(at: source, to: url(name))
        return name
    }

    static func remove(_ name: String) {
        guard isValidName(name) else { return }
        try? FileManager.default.removeItem(at: url(name))
    }

    /// All files any step of the routine uses (background music only on request – the watch doesn't play it).
    static func names(in routine: Routine, includeMusic: Bool = true) -> [String] {
        var names: [String] = []
        for step in routine.steps {
            names += step.affirmations.files.map(\.id)
            if includeMusic, step.music.source == .file { names.append(step.music.value) }
        }
        return names.filter(isValidName)
    }
}

/// Earlier runs on this device – for records (best plank, longest hold). No pulse in here.
enum RoutineHistory {
    private static let maxRuns = 400

    private static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("routine-runs.json")
    }

    static func load() -> [RoutineRun] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([RoutineRun].self, from: data)) ?? []
    }

    static func append(_ run: RoutineRun) {
        var runs = load()
        runs.append(run)
        if runs.count > maxRuns { runs.removeFirst(runs.count - maxRuns) }
        guard let data = try? JSONEncoder().encode(runs) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func bests(for routineID: String) -> RoutineBests {
        RoutineBests.from(load().filter { $0.routineID == routineID })
    }
}

extension LibraryService {
    /// One journal session per routine run (kind "routine") – it carries the daily streak across devices.
    /// Not written to Apple Health as mindful minutes: a routine with a cold shower is no meditation.
    @discardableResult
    static func logRoutine(_ run: RoutineRun, routine: Routine, moodAfter: Int = 0, note: String = "", source: LogSource, in context: ModelContext) -> SessionLog {
        let log = SessionLog(
            startedAt: run.startedAt,
            durationSeconds: run.seconds,
            title: routine.displayTitle,
            kind: .routine,
            source: source,
            practiceExternalID: routine.logID,
            plannedSeconds: routine.estimatedSeconds,
            moodAfter: moodAfter,
            note: note,
            completed: run.doneCount > 0,
            deviceName: DeviceInfo.name
        )
        context.insert(log)
        try? context.save()
        return log
    }

    /// Days in a row with the routine (any device).
    static func routineStreak(_ routineID: String, in context: ModelContext) -> Int {
        let id = Routine.logID(routineID)
        let descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate { $0.practiceExternalID == id && $0.completed })
        let logs = (try? context.fetch(descriptor)) ?? []
        return Insights.currentStreak(days: Set(logs.map(\.startedAt)))
    }

    /// The routine was done today (any device).
    static func routineDoneToday(_ routineID: String, in context: ModelContext) -> Bool {
        let id = Routine.logID(routineID)
        let start = Calendar.current.startOfDay(for: Date())
        var descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate { $0.practiceExternalID == id && $0.completed && $0.startedAt >= start })
        descriptor.fetchLimit = 1
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }
}
