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
    /// Your prayer list (each prayer a routine with one prayer step).
    nonisolated static let prayersKey = "routine.prayers"
    /// Your incantations (each a routine with one audio step; the recordings stay on the device).
    nonisolated static let incantationsKey = "routine.incantations"
    /// Sent to the watch in the application context.
    nonisolated static let contextKey = "routine"
    nonisolated static let prayersContextKey = "prayers"
    nonisolated static let incantationsContextKey = "incantations"

    private(set) var morning: Routine
    private(set) var prayers: [Routine]
    private(set) var incantations: [Routine]

    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.morningKey), let routine = Routine.decode(data) {
            morning = routine
        } else {
            morning = Routine.morning
        }
        prayers = UserDefaults.standard.data(forKey: Self.prayersKey).flatMap(Self.decodeList) ?? []
        incantations = UserDefaults.standard.data(forKey: Self.incantationsKey).flatMap(Self.decodeList) ?? []
        #if !os(watchOS)
        guard Self.usesCloud else { return }
        // A newer copy from the other device wins.
        if let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.morningKey), let routine = Routine.decode(data) {
            morning = routine
            UserDefaults.standard.set(data, forKey: Self.morningKey)
        }
        if let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.prayersKey), let list = Self.decodeList(data) {
            prayers = list
            UserDefaults.standard.set(data, forKey: Self.prayersKey)
        }
        if let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.incantationsKey), let list = Self.decodeList(data) {
            incantations = list
            UserDefaults.standard.set(data, forKey: Self.incantationsKey)
        }
        observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                          object: NSUbiquitousKeyValueStore.default, queue: .main) { note in
            // Over the iCloud quota the store reports its older copy – this device's newer one stays.
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            guard reason != NSUbiquitousKeyValueStoreQuotaViolationChange else {
                print("[Maria] Routine: iCloud key-value quota exceeded")
                return
            }
            MainActor.assumeIsolated { RoutineStore.shared.reloadFromCloud() }
        }
        // Asks iCloud for what changed while the app wasn't running (arrives through the notification above).
        NSUbiquitousKeyValueStore.default.synchronize()
        #endif
    }

    /// Screenshot runs have no entitlements – stay local there.
    private static var usesCloud: Bool { !MariaStore.isScreenshotRun }

    /// The morning routine, a prayer or an incantation of your lists.
    func routine(_ id: String) -> Routine? {
        if id == Routine.morningID { return morning }
        return prayers.first { $0.id == id } ?? incantations.first { $0.id == id }
    }

    /// Ready to run: prayer steps linked to your prayer list carry that prayer's text.
    func resolved(_ routine: Routine) -> Routine {
        routine.resolvingPrayers(prayers)
    }

    func save(_ routine: Routine) {
        guard routine.id == Routine.morningID else {
            if incantations.contains(where: { $0.id == routine.id }) {
                saveIncantation(routine)
            } else {
                savePrayer(routine)
            }
            return
        }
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

    // MARK: Prayer list

    private func savePrayer(_ prayer: Routine) {
        var prayer = prayer
        // The prayer's name is its step's name.
        if let step = prayer.prayerStep { prayer.title = step.title }
        // A prayer deleted meanwhile (another device, the list) isn't brought back by a late save.
        var list = prayers
        guard let i = list.firstIndex(where: { $0.id == prayer.id }), list[i] != prayer else { return }
        list[i] = prayer
        savePrayers(list)
    }

    func savePrayers(_ list: [Routine]) {
        // Nothing changed (e.g. a row dropped where it was): no write to iCloud and the watch.
        guard list != prayers || UserDefaults.standard.data(forKey: Self.prayersKey) == nil else { return }
        prayers = list
        guard let data = Self.encodeList(list) else { return }
        UserDefaults.standard.set(data, forKey: Self.prayersKey)
        #if !os(watchOS)
        if Self.usesCloud {
            NSUbiquitousKeyValueStore.default.set(data, forKey: Self.prayersKey)
            NSUbiquitousKeyValueStore.default.synchronize()
        }
        #endif
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
        #if os(iOS)
        WatchBridge.shared.syncRoutine()
        #endif
    }

    /// Removes a prayer. A routine step that used it keeps a copy of its text.
    func deletePrayer(_ id: String) {
        guard let prayer = prayers.first(where: { $0.id == id }) else { return }
        if morning.steps.contains(where: { $0.prayer.source == id }) {
            var routine = morning
            for i in routine.steps.indices where routine.steps[i].prayer.source == id {
                routine.steps[i].prayer.parts = prayer.prayerStep?.prayer.parts ?? []
                routine.steps[i].prayer.mode = prayer.prayerStep?.prayer.mode ?? .audio
                routine.steps[i].prayer.source = ""
            }
            save(routine)
        }
        savePrayers(prayers.filter { $0.id != id })
    }

    /// A copy of a prayer right after it ("… (copy)"), e.g. for a shorter version – with its own streak.
    @discardableResult
    func duplicatePrayer(_ id: String) -> Routine? {
        guard let i = prayers.firstIndex(where: { $0.id == id }) else { return nil }
        let original = prayers[i]
        var copy = original
        copy.id = "prayer-" + UUID().uuidString.lowercased()
        copy.title = tr("\(original.displayTitle) (copy)", "\(original.displayTitle) (Kopie)")
        for s in copy.steps.indices {
            // The prayer's name is its step's name.
            copy.steps[s].title = copy.title
            for p in copy.steps[s].prayer.parts.indices {
                copy.steps[s].prayer.parts[p].id = UUID().uuidString
            }
        }
        var list = prayers
        list.insert(copy, at: i + 1)
        savePrayers(list)
        return copy
    }

    /// A new, empty prayer at the end of the list.
    @discardableResult
    func addPrayer(title: String) -> Routine {
        let prayer = Routine.prayer(title: title)
        savePrayers(prayers + [prayer])
        return prayer
    }

    /// Prayers read from a text: a prayer with the same name is updated (what you know by heart stays known),
    /// the others are added. `linkMorning`: the morning routine's prayer step uses this one from now on.
    @discardableResult
    func importPrayers(_ imports: [PrayerImport], linkMorning: Int? = nil) -> [Routine] {
        var list = prayers
        var result: [Routine] = []
        for (n, item) in imports.enumerated() {
            let name = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = name.isEmpty ? tr("Prayer \(list.count + 1)", "Gebet \(list.count + 1)") : name
            let fresh = item.parts.enumerated().map { i, part -> PrayerPart in
                var copy = part
                copy.id = "part-\(n + 1)-\(i + 1)-" + UUID().uuidString.prefix(8).lowercased()
                return copy
            }
            if let i = list.firstIndex(where: { $0.title.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }),
               let s = list[i].steps.firstIndex(where: { $0.kind == .prayer }) {
                let learned = Set(list[i].steps[s].prayer.parts.filter { !$0.spoken }.map(\.text))
                list[i].steps[s].prayer.parts = fresh.map { part in
                    var copy = part
                    if learned.contains(part.text) { copy.spoken = false }
                    return copy
                }
                if !item.note.isEmpty { list[i].steps[s].note = item.note }
                result.append(list[i])
            } else {
                let prayer = Routine.prayer(title: title, note: item.note, parts: fresh)
                list.append(prayer)
                result.append(prayer)
            }
        }
        savePrayers(list)
        if let linkMorning, result.indices.contains(linkMorning),
           let s = morning.steps.firstIndex(where: { $0.kind == .prayer }) {
            var routine = morning
            routine.steps[s].prayer.source = result[linkMorning].id
            routine.steps[s].prayer.parts = []
            routine.steps[s].isEnabled = true
            save(routine)
        }
        return result
    }

    // MARK: Incantations

    private func saveIncantation(_ incantation: Routine) {
        var incantation = incantation
        if let step = incantation.audioStep, !step.title.isEmpty { incantation.title = step.title }
        var list = incantations
        guard let i = list.firstIndex(where: { $0.id == incantation.id }), list[i] != incantation else { return }
        list[i] = incantation
        saveIncantations(list)
    }

    func saveIncantations(_ list: [Routine]) {
        guard list != incantations || UserDefaults.standard.data(forKey: Self.incantationsKey) == nil else { return }
        incantations = list
        guard let data = Self.encodeList(list) else { return }
        UserDefaults.standard.set(data, forKey: Self.incantationsKey)
        #if !os(watchOS)
        if Self.usesCloud {
            NSUbiquitousKeyValueStore.default.set(data, forKey: Self.incantationsKey)
            NSUbiquitousKeyValueStore.default.synchronize()
        }
        #endif
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
        #if os(iOS)
        WatchBridge.shared.syncRoutine()
        #endif
    }

    /// Removes an incantation – and its recording, unless the morning routine or another incantation plays it.
    func deleteIncantation(_ id: String) {
        guard let incantation = incantations.first(where: { $0.id == id }) else { return }
        let rest = incantations.filter { $0.id != id }
        saveIncantations(rest)
        let used = Set(RoutineAudio.names(in: morning) + rest.flatMap { RoutineAudio.names(in: $0) })
        for name in RoutineAudio.names(in: incantation) where !used.contains(name) {
            RoutineAudio.remove(name)
        }
    }

    /// Recordings as incantations: one with the same name gets the new recording (the old file goes), the others
    /// are added. `morning`: the morning routine's incantation step plays this recording from now on.
    @discardableResult
    func importIncantations(_ files: [RoutineAudioFile], morning morningFile: RoutineAudioFile? = nil) -> [Routine] {
        var list = incantations
        var replaced: [String] = []
        var result: [Routine] = []
        for file in files {
            let title = file.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let i = list.firstIndex(where: { $0.title.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }),
               let s = list[i].steps.firstIndex(where: { $0.kind == .audio }) {
                replaced += list[i].steps[s].affirmations.files.map(\.id)
                list[i].steps[s].affirmations.files = [file]
                result.append(list[i])
            } else {
                let incantation = Routine.incantation(title: title.isEmpty ? tr("Incantation \(list.count + 1)", "Incantation \(list.count + 1)") : title,
                                                      files: [file])
                list.append(incantation)
                result.append(incantation)
            }
        }
        saveIncantations(list)
        if let morningFile, let s = morning.steps.firstIndex(where: { $0.kind == .audio }) {
            var routine = morning
            replaced += routine.steps[s].affirmations.files.map(\.id)
            routine.steps[s].affirmations.files = [morningFile]
            routine.steps[s].isEnabled = true
            save(routine)
        }
        let used = Set(RoutineAudio.names(in: morning) + incantations.flatMap { RoutineAudio.names(in: $0) })
        for name in Set(replaced) where !used.contains(name) {
            RoutineAudio.remove(name)
        }
        return result
    }

    /// An incantation runs only where its recording is (the Mac may not have it, the watch gets it a bit later).
    func isPlayable(_ incantation: Routine) -> Bool {
        guard let step = incantation.audioStep else { return false }
        return step.affirmations.files.contains { RoutineAudio.exists($0.id) } || !step.affirmations.lines.isEmpty
    }

    nonisolated static func encodeList(_ list: [Routine]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(list)
    }

    nonisolated static func decodeList(_ data: Data) -> [Routine]? {
        try? JSONDecoder().decode([Routine].self, from: data)
    }

    // MARK: Watch

    /// The routine as JSON for the watch.
    var contextData: Data? { morning.encoded() }

    /// The prayer list for the watch – compressed, the application context is small.
    var prayersContextData: Data? { Self.compressed(prayers) }

    /// The incantation list for the watch.
    var incantationsContextData: Data? { Self.compressed(incantations) }

    private static func compressed(_ list: [Routine]) -> Data? {
        guard !list.isEmpty, let data = encodeList(list) else { return nil }
        return try? (data as NSData).compressed(using: .lzfse) as Data
    }

    private static func decompressed(_ compressed: Data?) -> [Routine]? {
        guard let compressed else { return [] }
        guard let data = try? (compressed as NSData).decompressed(using: .lzfse) as Data else { return nil }
        return decodeList(data)
    }

    /// The watch got a routine from the iPhone.
    func apply(_ data: Data) {
        guard let routine = Routine.decode(data), routine != morning else { return }
        morning = routine
        UserDefaults.standard.set(data, forKey: Self.morningKey)
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
    }

    /// The watch got the prayer list from the iPhone (nil: the list is empty there).
    func applyPrayers(_ compressed: Data?) {
        guard let list = Self.decompressed(compressed), list != prayers else { return }
        prayers = list
        if let data = Self.encodeList(list) { UserDefaults.standard.set(data, forKey: Self.prayersKey) }
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
    }

    /// The watch got the incantation list from the iPhone (nil: the list is empty there).
    func applyIncantations(_ compressed: Data?) {
        guard let list = Self.decompressed(compressed), list != incantations else { return }
        incantations = list
        if let data = Self.encodeList(list) { UserDefaults.standard.set(data, forKey: Self.incantationsKey) }
        NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
    }

    #if !os(watchOS)
    private func reloadFromCloud() {
        var changed = false
        if let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.morningKey),
           let routine = Routine.decode(data), routine != morning {
            morning = routine
            UserDefaults.standard.set(data, forKey: Self.morningKey)
            changed = true
        }
        if let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.prayersKey),
           let list = Self.decodeList(data), list != prayers {
            prayers = list
            UserDefaults.standard.set(data, forKey: Self.prayersKey)
            changed = true
        }
        if let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.incantationsKey),
           let list = Self.decodeList(data), list != incantations {
            incantations = list
            UserDefaults.standard.set(data, forKey: Self.incantationsKey)
            changed = true
        }
        guard changed else { return }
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
    /// Created once – `exists` and `url` are asked many times (editor rows, the running step, the watch transfer).
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("RoutineAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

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
        var runs: [RoutineRun] = []
        if let data = try? Data(contentsOf: url) {
            if let decoded = try? JSONDecoder().decode([RoutineRun].self, from: data) {
                runs = decoded
            } else {
                // Unreadable (e.g. written by a newer version): keep it aside instead of overwriting the history.
                let aside = url.deletingLastPathComponent().appendingPathComponent("routine-runs.unreadable.json")
                try? data.write(to: aside, options: .atomic)
            }
        }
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
            kind: routine.logKind,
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
