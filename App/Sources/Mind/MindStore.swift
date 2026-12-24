import Foundation
import SwiftData
import Observation
import MariaCore

/// The Mind module's own data on this device: the writing journal, the person's base (profile, goals, memory notes,
/// coach style) and the weekly checks – JSON files in Application Support/Mind, never SwiftData, never iCloud, never
/// the App Group. Also the Mind and Soul score of the last 28 days, worked out from what Maria records.
///
/// Only the daily score numbers leave the device: iCloud key-value storage `mind.scores` holds per day the value of
/// the device with the most data, so every device delivers the same number to Hera. Screenshot, demo and preview runs
/// keep everything local (no key-value store, no exchange); previews write nothing.
@MainActor
@Observable
final class MindStore {
    static let shared = MindStore()

    /// Newest first.
    private(set) var entries: [MindJournalEntry] = []
    private(set) var profile: MindProfile = .empty
    /// Newest first.
    private(set) var weeklyChecks: [MindWeeklyCheck] = []
    /// Nil until the first refresh.
    private(set) var today: MindScoreReport?
    /// The last 28 days, oldest first (today last).
    private(set) var history: [MindScoreReport] = []
    private(set) var isLoaded = false
    private(set) var lastRefresh: Date?

    /// Posted after `deleteAllMindData()`.
    nonisolated static let didDeleteAll = Notification.Name("at.binisoft.maria.mind.didDeleteAll")

    /// The days of score history the store keeps.
    nonisolated static let historyDays = 28
    /// iCloud key-value store: the merged score map.
    nonisolated static let scoresKey = "mind.scores"
    /// Days the score map keeps (and the exchange gets).
    nonisolated static let scoreDays = 63
    /// UserDefaults: this device's token in the score map.
    nonisolated static let deviceTokenKey = "mind.deviceToken"
    /// The coach chat (written by the coach), in the same folder.
    nonisolated static let chatFileName = "coach-chat.json"

    nonisolated static let journalFileName = "journal.json"
    nonisolated static let profileFileName = "profile.json"
    nonisolated static let weeklyFileName = "weekly.json"

    /// Application Support/Mind – Mind-Screenshots in screenshot runs (their own local data).
    nonisolated static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(MariaStore.isScreenshotRun ? "Mind-Screenshots" : "Mind", isDirectory: true)
    }

    /// Atomic, and on iOS readable from the first unlock on (background refreshes) – the coach chat uses the same.
    nonisolated static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return [.atomic]
        #endif
    }

    /// SwiftUI previews: read nothing that matters, write nothing.
    nonisolated static var isPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    /// The real app with iCloud: no screenshot or demo run, no preview.
    private var usesCloud: Bool { ThaliaSync.isAllowed && !Self.isPreview }

    @ObservationIgnored private var kvsObserver: NSObjectProtocol?
    @ObservationIgnored private var pendingRefresh: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var lastGathered: MindSignals.Gathered?
    @ObservationIgnored private var cachedToken: String?

    private init() {
        load()
        guard usesCloud else { return }
        kvsObserver = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                             object: NSUbiquitousKeyValueStore.default, queue: .main) { note in
            let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            // Over the quota the store reports its older copy – this device's numbers stay.
            guard reason != NSUbiquitousKeyValueStoreQuotaViolationChange else { return }
            guard keys.isEmpty || keys.contains(MindStore.scoresKey) else { return }
            MainActor.assumeIsolated { MindStore.shared.mergeScores() }
        }
        NSUbiquitousKeyValueStore.default.synchronize()
    }

    // MARK: - Files

    /// Reads the files once. A file that exists but can't be opened yet (iOS before the first unlock) keeps the store
    /// unloaded – nothing is written until it was read. A file that opens but gives nothing (a newer version, damage)
    /// is copied aside before anything is written over it.
    func load() {
        guard !isLoaded else { return }
        var complete = true
        switch read(Self.journalFileName) {
        case .data(let data):
            let decoded = MindJournalBook.decode(data)
            if decoded.isEmpty { keepAsideIfUnread(Self.journalFileName, data, empty: try? MindJournalBook.encode([])) }
            entries = decoded.sorted { $0.createdAt > $1.createdAt }
        case .missing: break
        case .locked: complete = false
        }
        switch read(Self.profileFileName) {
        case .data(let data):
            let decoded = MindJournalBook.decodeProfile(data)
            if decoded == .empty { keepAsideIfUnread(Self.profileFileName, data, empty: try? MindJournalBook.encodeProfile(.empty)) }
            profile = decoded
        case .missing: break
        case .locked: complete = false
        }
        switch read(Self.weeklyFileName) {
        case .data(let data):
            let decoded = MindJournalBook.decodeWeekly(data)
            if decoded.isEmpty { keepAsideIfUnread(Self.weeklyFileName, data, empty: try? MindJournalBook.encodeWeekly([])) }
            weeklyChecks = decoded.sorted { $0.date > $1.date }
        case .missing: break
        case .locked: complete = false
        }
        isLoaded = complete
    }

    private enum FileRead {
        case missing
        case data(Data)
        /// There, but not readable right now.
        case locked
    }

    private func read(_ name: String) -> FileRead {
        let url = Self.folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .locked }
        return data.isEmpty ? .missing : .data(data)
    }

    /// A file that held more than an empty list but gave nothing: copied aside once (by size), so the next write
    /// can't lose it.
    private func keepAsideIfUnread(_ name: String, _ data: Data, empty: Data?) {
        guard !Self.isPreview, data.count > (empty?.count ?? 0) + 32 else { return }
        let aside = Self.folder.appendingPathComponent(name.replacingOccurrences(of: ".json", with: ".unreadable-\(data.count).json"))
        guard !FileManager.default.fileExists(atPath: aside.path) else { return }
        try? data.write(to: aside, options: Self.writeOptions)
        print("[Maria] Mind: \(name) could not be read – kept aside")
    }

    private func write(_ name: String, _ data: Data?) {
        // Never over a file that wasn't read.
        guard !Self.isPreview, isLoaded, let data else { return }
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try data.write(to: Self.folder.appendingPathComponent(name), options: Self.writeOptions)
        } catch {
            print("[Maria] Mind: \(name) not written: \(error)")
        }
    }

    private func persistJournal() { write(Self.journalFileName, try? MindJournalBook.encode(entries)) }
    private func persistProfile() { write(Self.profileFileName, try? MindJournalBook.encodeProfile(profile)) }
    private func persistWeekly() { write(Self.weeklyFileName, try? MindJournalBook.encodeWeekly(weeklyChecks)) }

    /// After a Mind save: the score follows soon, the exchange after that.
    private func didChange(affectsScore: Bool) {
        if affectsScore { scheduleRefresh() }
        ThaliaSync.shared.schedule(after: ThaliaSync.saveDelay)
    }

    // MARK: - Journal

    func entry(_ id: UUID) -> MindJournalEntry? {
        load()
        return entries.first { $0.id == id }
    }

    /// Inserts or replaces by id; `updatedAt` becomes now.
    func save(_ entry: MindJournalEntry) {
        load()
        var entry = entry
        entry.updatedAt = Date()
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
        entries.sort { $0.createdAt > $1.createdAt }
        persistJournal()
        didChange(affectsScore: true)
    }

    func delete(entryID: UUID) {
        load()
        guard entries.contains(where: { $0.id == entryID }) else { return }
        entries.removeAll { $0.id == entryID }
        persistJournal()
        didChange(affectsScore: true)
    }

    func setSharing(_ sharing: MindSharing, part: UUID, entry: UUID) {
        load()
        guard let index = entries.firstIndex(where: { $0.id == entry }),
              let partIndex = entries[index].parts.firstIndex(where: { $0.id == part }),
              entries[index].parts[partIndex].sharing != sharing else { return }
        entries[index].parts[partIndex].sharing = sharing
        persistJournal()
        didChange(affectsScore: false)
    }

    func setSharing(_ sharing: MindSharing, allPartsOf entry: UUID) {
        load()
        guard let index = entries.firstIndex(where: { $0.id == entry }) else { return }
        var changed = false
        for partIndex in entries[index].parts.indices where entries[index].parts[partIndex].sharing != sharing {
            entries[index].parts[partIndex].sharing = sharing
            changed = true
        }
        guard changed else { return }
        persistJournal()
        didChange(affectsScore: false)
    }

    // MARK: - Weekly check

    /// Inserts or replaces by id.
    func saveWeekly(_ check: MindWeeklyCheck) {
        load()
        if let index = weeklyChecks.firstIndex(where: { $0.id == check.id }) {
            weeklyChecks[index] = check
        } else {
            weeklyChecks.append(check)
        }
        weeklyChecks.sort { $0.date > $1.date }
        persistWeekly()
        didChange(affectsScore: true)
    }

    var lastWeekly: MindWeeklyCheck? { weeklyChecks.first }

    /// No check within the last 7 days.
    var weeklyDue: Bool {
        guard let last = lastWeekly else { return true }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last.date),
                                           to: calendar.startOfDay(for: Date())).day ?? 7
        return days >= 7
    }

    // MARK: - Profile, goals, memory

    func updateProfile(_ change: (inout MindProfile) -> Void) {
        load()
        var updated = profile
        change(&updated)
        guard updated != profile else { return }
        if updated.baseText != profile.baseText, updated.baseUpdatedAt == profile.baseUpdatedAt {
            updated.baseUpdatedAt = updated.baseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : Date()
        }
        profile = updated
        persistProfile()
        didChange(affectsScore: false)
    }

    func addGoal(title: String, why: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let why = why.trimmingCharacters(in: .whitespacesAndNewlines)
        updateProfile { profile in
            // The same open goal twice (a proposal confirmed again) stays one.
            guard !profile.goals.contains(where: { !$0.isDone && $0.title.caseInsensitiveCompare(title) == .orderedSame }) else { return }
            profile.goals.append(MindGoal(title: title, why: why, createdAt: Date()))
        }
    }

    func setGoalDone(_ id: UUID, done: Bool) {
        updateProfile { profile in
            guard let index = profile.goals.firstIndex(where: { $0.id == id }), profile.goals[index].isDone != done else { return }
            profile.goals[index].doneAt = done ? Date() : nil
        }
    }

    func deleteGoal(_ id: UUID) {
        updateProfile { profile in profile.goals.removeAll { $0.id == id } }
    }

    func addMemory(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        updateProfile { profile in
            guard !profile.memory.contains(where: { $0.text == text }) else { return }
            profile.memory.append(MindMemoryNote(text: text, createdAt: Date()))
        }
    }

    func deleteMemory(_ id: UUID) {
        updateProfile { profile in profile.memory.removeAll { $0.id == id } }
    }

    // MARK: - Score

    /// Gathers the inputs (check-ins, sessions, routine, goals, journal), works out the last 28 days, keeps the
    /// numbers in step with the other devices and tells the exchange.
    func refresh(context: ModelContext) async {
        load()
        generation += 1
        let token = generation
        let now = Date()
        let gathered = MindSignals.gather(context: context, entries: entries, now: now)
        let inputs = gathered.days
        let weekly = weeklyChecks
        let settings = gathered.settings
        let day = gathered.today
        let count = Self.historyDays
        let reports = await Task.detached(priority: .userInitiated) {
            MindScoreEngine.history(endingOn: day, count: count, days: inputs, weekly: weekly, settings: settings)
        }.value
        // A newer refresh (or deleting everything) came in meanwhile: that one counts.
        guard token == generation else { return }
        lastGathered = gathered
        history = reports
        today = reports.last
        lastRefresh = now
        if usesCloud, !Self.isInMemory(context) {
            mergeScores()
        }
        ThaliaSync.shared.schedule(after: ThaliaSync.saveDelay)
    }

    /// A refresh shortly after a Mind save (several saves in a row: one refresh).
    private func scheduleRefresh(after delay: TimeInterval = 0.8) {
        guard !Self.isPreview else { return }
        pendingRefresh?.cancel()
        pendingRefresh = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MindStore.shared.refresh(context: MariaStore.shared.mainContext)
        }
    }

    private static func isInMemory(_ context: ModelContext) -> Bool {
        context.container.configurations.contains { $0.isStoredInMemoryOnly }
    }

    // MARK: - Coach snapshot

    /// What the coach's tools may read, fresh. Private journal parts carry no text, the base only when the person
    /// shares it, sessions never their notes.
    func coachSnapshot(context: ModelContext) async -> MindCoachSnapshot {
        await refresh(context: context)
        let now = Date()
        let gathered = lastGathered ?? MindSignals.gather(context: context, entries: entries, now: now)
        let first = MindDays.day(gathered.today, adding: -(MindSignals.snapshotDays - 1)) ?? gathered.today
        let sessions = gathered.sessions.filter { $0.day >= first }
        let routines = gathered.routines.filter { $0.day >= first }
        var shownProfile = profile
        if !shownProfile.shareBase { shownProfile.baseText = "" }
        return MindCoachSnapshot(
            today: gathered.today,
            reports: history,
            checkIns: gathered.checkIns,
            sessions: sessions,
            routines: routines,
            journal: entries.map(Self.withoutPrivateText),
            weekly: weeklyChecks,
            profile: shownProfile,
            chosenGoals: MindSignals.chosenGoals,
            practices: MindSignals.practices(context: context),
            spiritualChosen: MindSignals.spiritualChosen,
            streak: gathered.streak
        )
    }

    /// Parts Maria may not read keep their place (and count) but lose their text.
    nonisolated private static func withoutPrivateText(_ entry: MindJournalEntry) -> MindJournalEntry {
        var copy = entry
        for index in copy.parts.indices where !copy.parts[index].isShared {
            let empty = copy.parts[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            copy.parts[index].text = empty ? "" : "[private]"
        }
        return copy
    }

    // MARK: - Score sync (iCloud key-value store)

    /// One day in `mind.scores`: the numbers, the data coverage (0…1) and the device that wrote them.
    struct SyncedScore: Codable, Equatable {
        var m: Int?
        var s: Int?
        var c: Double
        var d: String
    }

    /// The day's values of the device with the most data – this device's own values when its coverage is at least the
    /// stored one or the stored values are its own. On equal coverage the lower device token wins, so two devices
    /// never take turns overwriting each other.
    func mergeScores() {
        guard usesCloud, !history.isEmpty else { return }
        let store = NSUbiquitousKeyValueStore.default
        var map = Self.decodeScores(store.object(forKey: Self.scoresKey))
        let before = map
        let token = deviceToken()
        for report in history where Self.isDay(report.day) {
            let mind = report.mind.value
            let soul = report.soul.value
            let stored = map[report.day]
            guard mind != nil || soul != nil else {
                // Nothing to say for that day any more: take back only what this device wrote.
                if stored?.d == token { map[report.day] = nil }
                continue
            }
            let coverage = (max(report.mind.coverage, report.soul.coverage) * 1000).rounded() / 1000
            let own = SyncedScore(m: mind, s: soul, c: coverage.isFinite ? coverage : 0, d: token)
            if let other = stored, other.d != token {
                let wins = own.c > other.c || (own.c == other.c && token < other.d)
                guard wins else { continue }
            }
            map[report.day] = own
        }
        prune(&map)
        guard map != before else { return }
        guard let data = Self.encodeScores(map) else { return }
        store.set(data, forKey: Self.scoresKey)
        store.synchronize()
        ThaliaSync.shared.schedule()
    }

    /// The Mind and Soul numbers per day for Hera and Thalia, oldest first, at most the last 63 days: the merged map
    /// (the same on every device), this device's own numbers for days the map doesn't have yet. Screenshot, demo and
    /// preview runs: this device's numbers only (they never deliver anything).
    func scoresForExchange() -> [MariaExchangeScore] {
        let today = MindDays.day(Date())
        guard let first = MindDays.day(today, adding: -(Self.scoreDays - 1)) else { return [] }
        var byDay: [String: MariaExchangeScore] = [:]
        for report in history where report.day >= first && report.day <= today && Self.isDay(report.day) {
            guard report.mind.value != nil || report.soul.value != nil else { continue }
            byDay[report.day] = MariaExchangeScore(day: report.day, mind: report.mind.value, soul: report.soul.value)
        }
        if usesCloud {
            let map = Self.decodeScores(NSUbiquitousKeyValueStore.default.object(forKey: Self.scoresKey))
            for (day, score) in map where day >= first && day <= today && Self.isDay(day) {
                guard score.m != nil || score.s != nil else { continue }
                byDay[day] = MariaExchangeScore(day: day, mind: score.m, soul: score.s)
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    /// Drops days older than 63 days (and keys that are no day).
    private func prune(_ map: inout [String: SyncedScore]) {
        let today = MindDays.day(Date())
        guard let first = MindDays.day(today, adding: -(Self.scoreDays - 1)) else { return }
        for day in map.keys where day < first || !Self.isDay(day) {
            map[day] = nil
        }
    }

    /// Takes this device's entries out of the map.
    private func removeOwnScores() {
        guard usesCloud else { return }
        let store = NSUbiquitousKeyValueStore.default
        var map = Self.decodeScores(store.object(forKey: Self.scoresKey))
        let token = deviceToken()
        let before = map
        for (day, score) in map where score.d == token { map[day] = nil }
        prune(&map)
        guard map != before else { return }
        if map.isEmpty {
            store.removeObject(forKey: Self.scoresKey)
        } else if let data = Self.encodeScores(map) {
            store.set(data, forKey: Self.scoresKey)
        }
        store.synchronize()
    }

    /// Tolerant: a broken day is left out, the rest stays.
    nonisolated static func decodeScores(_ value: Any?) -> [String: SyncedScore] {
        let data: Data
        if let raw = value as? Data {
            data = raw
        } else if let text = value as? String {
            data = Data(text.utf8)
        } else {
            return [:]
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        var map: [String: SyncedScore] = [:]
        for (day, raw) in object {
            guard let fields = raw as? [String: Any], let device = fields["d"] as? String, !device.isEmpty else { continue }
            let coverage = (fields["c"] as? NSNumber)?.doubleValue ?? 0
            map[day] = SyncedScore(m: score(fields["m"]), s: score(fields["s"]),
                                   c: coverage.isFinite ? min(1, max(0, coverage)) : 0, d: device)
        }
        return map
    }

    nonisolated private static func score(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        let double = number.doubleValue
        guard double.isFinite else { return nil }
        return min(100, max(0, Int(double.rounded())))
    }

    nonisolated static func encodeScores(_ map: [String: SyncedScore]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(map)
    }

    /// "yyyy-MM-dd"
    nonisolated static func isDay(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2 else { return false }
        return parts.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isNumber } }
    }

    /// A random id for this device in the score map, made once. A copy of the settings restored onto another device
    /// (a backup) must not share it – so a marker file that is excluded from backups has to agree, otherwise the
    /// device takes a new one.
    private func deviceToken() -> String {
        if let cachedToken { return cachedToken }
        let defaults = UserDefaults.standard
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var marker = base.appendingPathComponent("mind-device-token.txt")
        let stored = defaults.string(forKey: Self.deviceTokenKey) ?? ""
        let local = (try? String(contentsOf: marker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !stored.isEmpty, stored == local {
            cachedToken = stored
            return stored
        }
        let token = UUID().uuidString.lowercased()
        defaults.set(token, forKey: Self.deviceTokenKey)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try? Data(token.utf8).write(to: marker, options: Self.writeOptions)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? marker.setResourceValues(values)
        cachedToken = token
        return token
    }

    // MARK: - Export and delete

    /// Everything of the Mind module in one JSON file, for the person's own backup.
    func exportData() -> Data {
        load()
        let export = MindExport(app: "Maria", kind: "mind-export", version: 1, exportedAt: Date(), journal: entries,
                                profile: profile, weekly: weeklyChecks)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(export)) ?? Data("{}".utf8)
    }

    private struct MindExport: Encodable {
        let app: String
        let kind: String
        let version: Int
        let exportedAt: Date
        let journal: [MindJournalEntry]
        let profile: MindProfile
        let weekly: [MindWeeklyCheck]
    }

    /// Journal, base, goals, memory notes, weekly checks, the coach chat and this device's synced scores.
    func deleteAllMindData() {
        isLoaded = true
        generation += 1
        pendingRefresh?.cancel()
        pendingRefresh = nil
        entries = []
        profile = .empty
        weeklyChecks = []
        today = nil
        history = []
        lastRefresh = nil
        lastGathered = nil
        if !Self.isPreview {
            let manager = FileManager.default
            for name in [Self.journalFileName, Self.profileFileName, Self.weeklyFileName, Self.chatFileName] {
                try? manager.removeItem(at: Self.folder.appendingPathComponent(name))
            }
            // Copies kept aside and anything else of Mind in the folder.
            try? manager.removeItem(at: Self.folder)
        }
        removeOwnScores()
        NotificationCenter.default.post(name: Self.didDeleteAll, object: nil)
        ThaliaSync.shared.schedule(after: ThaliaSync.saveDelay)
        // The numbers from sessions and check-ins stay – worked out again without the journal and the checks.
        scheduleRefresh()
    }

    // MARK: - Debug (screenshot runs)

    #if DEBUG
    /// Replaces the Mind data with demo data (`MindDemo`, screenshot runs only).
    func debugReplace(entries: [MindJournalEntry], weekly: [MindWeeklyCheck], profile: MindProfile) {
        guard MariaStore.isScreenshotRun else { return }
        isLoaded = true
        self.entries = entries.sorted { $0.createdAt > $1.createdAt }
        weeklyChecks = weekly.sorted { $0.date > $1.date }
        self.profile = profile
        persistJournal()
        persistWeekly()
        persistProfile()
    }

    /// Empties the Mind data of a screenshot run (files and numbers; no notification).
    func debugClear() {
        guard MariaStore.isScreenshotRun else { return }
        isLoaded = true
        generation += 1
        entries = []
        weeklyChecks = []
        profile = .empty
        today = nil
        history = []
        lastRefresh = nil
        lastGathered = nil
        try? FileManager.default.removeItem(at: Self.folder)
    }
    #endif
}
