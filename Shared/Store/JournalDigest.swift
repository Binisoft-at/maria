import Foundation
import SwiftData
import Observation
import MariaCore

/// Everything the summaries need from the journal, made in one pass off the main thread: day totals, streaks,
/// what was done today, routine and prayer days. Views read this instead of keeping their own query over every
/// session (each of those refetched and re-walked the whole journal on every save). Platform-neutral – the watch
/// can use it too. Nothing here is stored: it is rebuilt from SwiftData, so it never touches the CloudKit schema.
struct JournalDigest: Sendable, Equatable {
    /// One session of the last weeks, small enough to keep for charts.
    struct Entry: Sendable, Equatable {
        var day: Date
        var kindRaw: String
        var sourceRaw: String
        var seconds: Double
    }

    /// Midnight of the day the digest was made for.
    var today: Date = Calendar.current.startOfDay(for: Date())
    /// Seconds per day (midnight) over the whole journal.
    var dayTotals: [Date: Double] = [:]
    var totalSeconds: Double = 0
    var sessionCount = 0
    var moodLiftSum = 0
    var moodLiftCount = 0
    /// `practiceExternalID`s finished today (practices, routines, prayers, incantations).
    var doneToday: Set<String> = []
    /// Days (midnight) with a finished session per routine log id ("routine.morning", "routine.prayer-…").
    var routineDays: [String: Set<Date>] = [:]
    /// Sessions of the last `JournalDigest.recentDays` days, newest first.
    var recent: [Entry] = []
    /// True once a digest was really made (an empty journal is a real result too).
    var isLoaded = false

    static let recentDays = 92
    static let empty = JournalDigest()

    var days: Set<Date> { Set(dayTotals.keys) }
    var streak: Int { Insights.currentStreak(days: days, today: today) }
    var longestStreak: Int { Insights.longestStreak(days: days) }
    var avgMoodLift: Double? { moodLiftCount == 0 ? nil : Double(moodLiftSum) / Double(moodLiftCount) }

    func seconds(on day: Date) -> Double { dayTotals[day] ?? 0 }

    /// Seconds over the last `count` days, today included.
    func seconds(lastDays count: Int, calendar: Calendar = .current) -> Double {
        guard let start = calendar.date(byAdding: .day, value: -(count - 1), to: today) else { return 0 }
        return dayTotals.reduce(0) { $0 + ($1.key >= start && $1.key <= today ? $1.value : 0) }
    }

    func isDoneToday(_ id: String) -> Bool { doneToday.contains(id) }

    /// Days in a row with a routine, prayer or incantation (its log id).
    func routineStreak(_ logID: String) -> Int {
        Insights.currentStreak(days: routineDays[logID] ?? [], today: today)
    }

    /// One pass over the sessions (any order).
    static func make(from logs: [SessionLog], today date: Date = Date(), calendar: Calendar = .current) -> JournalDigest {
        var digest = JournalDigest()
        let today = calendar.startOfDay(for: date)
        digest.today = today
        let recentStart = calendar.date(byAdding: .day, value: -(recentDays - 1), to: today) ?? today
        var recent: [(start: Date, entry: Entry)] = []
        for log in logs {
            let start = log.startedAt
            let day = calendar.startOfDay(for: start)
            let seconds = log.durationSeconds
            digest.dayTotals[day, default: 0] += seconds
            digest.totalSeconds += seconds
            digest.sessionCount += 1
            if let delta = log.moodDelta {
                digest.moodLiftSum += delta
                digest.moodLiftCount += 1
            }
            let id = log.practiceExternalID
            if log.completed, !id.isEmpty {
                if day == today { digest.doneToday.insert(id) }
                if id.hasPrefix("routine.") { digest.routineDays[id, default: []].insert(day) }
            }
            if day >= recentStart {
                recent.append((start: start, entry: Entry(day: day, kindRaw: log.kindRaw, sourceRaw: log.sourceRaw, seconds: seconds)))
            }
        }
        digest.recent = recent.sorted { $0.start > $1.start }.map { $0.entry }
        digest.isLoaded = true
        return digest
    }
}

/// Makes the digest on its own context, away from the main thread.
@ModelActor
actor JournalDigester {
    func make(today: Date) -> JournalDigest {
        var descriptor = FetchDescriptor<SessionLog>()
        descriptor.propertiesToFetch = [\.startedAt, \.durationSeconds, \.kindRaw, \.sourceRaw, \.practiceExternalID,
                                        \.completed, \.moodBefore, \.moodAfter]
        let logs = (try? modelContext.fetch(descriptor)) ?? []
        return JournalDigest.make(from: logs, today: today)
    }
}

/// The shared journal digest. Rebuilt shortly after anything is saved (a finished session, a mood tap, an import)
/// and when the day changes – coalesced, so a burst of saves costs one pass.
@MainActor
@Observable
final class JournalStats {
    static let shared = JournalStats()

    private(set) var digest = JournalDigest.empty

    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false

    private init() {}

    /// Starts listening and makes the first digest. Safe to call more than once.
    func start(container: ModelContainer) {
        guard self.container == nil else { return }
        self.container = container
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { JournalStats.shared.setNeedsRefresh() }
        }
        refresh()
    }

    /// Something changed (a save, records from iCloud, a new day): rebuild soon.
    func setNeedsRefresh(after delay: TimeInterval = 0.35) {
        guard container != nil else { return }
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// The day changed while the app stayed open: today's numbers start over.
    func refreshIfNewDay() {
        if !Calendar.current.isDateInToday(digest.today) { refresh() }
    }

    private func refresh() {
        guard let container else { return }
        // One pass at a time; a change during a pass asks for exactly one more.
        guard !running else {
            again = true
            return
        }
        running = true
        Task { @MainActor [weak self] in
            let made = await JournalStats.makeDigest(container, today: Date())
            guard let self else { return }
            if made != self.digest { self.digest = made }
            self.running = false
            if self.again {
                self.again = false
                self.refresh()
            }
        }
    }

    /// A fresh context per pass (it always reads what is saved now), set up away from the main actor – a model actor
    /// made on the main thread would do its work there.
    private nonisolated static func makeDigest(_ container: ModelContainer, today: Date) async -> JournalDigest {
        await JournalDigester(modelContainer: container).make(today: today)
    }
}
