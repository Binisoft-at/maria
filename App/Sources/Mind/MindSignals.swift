import Foundation
import SwiftData
import MariaCore

/// Turns what Maria already records into the Mind module's plain inputs: one `MindDayInput` per day for the score and
/// the pieces of the coach snapshot. Reads check-ins (this device), sessions (SwiftData, synced), the morning routine,
/// the goals and the writing journal. Never reads Apple Health, never copies a session note, never a prayer or
/// incantation title.
@MainActor
enum MindSignals {
    /// The days the score inputs cover: 28 reports, each looking at the 7 days that end on it, plus some room.
    static let inputDays = 40
    /// The days the coach snapshot covers.
    static let snapshotDays = 28

    /// Seed practices that count for the heart: kindness, compassion, gratitude, values and future visualisations,
    /// prayers. Only ids that exist in the seed library.
    static let heartPracticeIDs: Set<String> = [
        "evening-gratitude", "loving-kindness", "self-compassion-break", "rain", "tonglen",
        "future-self", "best-possible-self", "serenity-prayer", "centering-prayer", "dhikr",
    ]
    /// Seed practices that also count as a gratitude note.
    static let gratitudePracticeIDs: Set<String> = ["evening-gratitude"]

    /// "routine.morning"
    static var morningLogID: String { Routine.logID(Routine.morningID) }
    /// Sessions of the prayer list: "routine.prayer-<id>".
    static let prayerLogPrefix = "routine.prayer-"
    /// Sessions of the incantation list: "routine.incantation-<id>".
    static let incantationLogPrefix = "routine.incantation-"

    /// Everything one pass over the app's data gives.
    struct Gathered {
        /// "yyyy-MM-dd" today.
        var today: String
        /// The last `inputDays` days, oldest first (today last).
        var days: [MindDayInput]
        /// Sessions of the last `inputDays` days, newest first – no notes, prayer and incantation titles left out.
        var sessions: [MindSessionSummary]
        /// Rituals per day for the last `inputDays` days, oldest first.
        var routines: [MindRoutineDay]
        /// Check-ins on this device, newest first.
        var checkIns: [CheckInRecord]
        var settings: MindScoreSettings
        /// Days in a row with a session.
        var streak: Int
    }

    // MARK: - One pass

    static func gather(context: ModelContext, entries: [MindJournalEntry], now: Date = Date(),
                       calendar: Calendar = .current) -> Gathered {
        let todayStart = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(inputDays - 1), to: todayStart) ?? todayStart
        var dates: [Date] = []
        for offset in 0..<inputDays {
            if let date = calendar.date(byAdding: .day, value: offset, to: start) { dates.append(date) }
        }
        let dayNames = dates.map { MindDays.day($0) }
        let window = Set(dayNames)
        let today = MindDays.day(now)

        let sessions = Self.sessions(context: context, since: start)
        let checkIns = Self.checkIns()
        let journal = MindJournalBook.daySignals(entries)
        let goalKinds = Set(UserGoal.saved.flatMap(\.kinds).map(\.rawValue))

        // Per day: what the sessions add.
        var perDay: [String: MindDayInput] = [:]
        var morningDone = Set<String>()
        var prayers: [String: Int] = [:]
        var incantations: [String: Int] = [:]
        for session in sessions {
            let day = session.day
            var input = perDay[day] ?? MindDayInput(day: day)
            if (1...5).contains(session.moodAfter) {
                input.sessionMoodsAfter.append(session.moodAfter)
                if (1...5).contains(session.moodBefore) { input.moodLifts.append(session.moodAfter - session.moodBefore) }
            }
            if session.completed {
                // Minutes like the exchange's mindful minutes: completed, sleep sounds and routines left out.
                if !MariaExchange.kindsWithoutMinutes.contains(session.kindRaw), session.minutes > 0 {
                    input.mindfulMinutes += session.minutes
                    if goalKinds.contains(session.kindRaw) { input.goalMinutes += session.minutes }
                }
                let id = session.practiceID
                if id == morningLogID { morningDone.insert(day) }
                if id.hasPrefix(prayerLogPrefix) { prayers[day, default: 0] += 1 }
                if id.hasPrefix(incantationLogPrefix) { incantations[day, default: 0] += 1 }
                if isHeartPractice(id: id, kindRaw: session.kindRaw) { input.heartPractices += 1 }
                if gratitudePracticeIDs.contains(id) { input.gratitudeNotes += 1 }
            }
            perDay[day] = input
        }

        // The journal digest knows the morning routine days too (the same sessions, already digested).
        let digest = JournalStats.shared.digest
        if digest.isLoaded, let routineDates = digest.routineDays[morningLogID] {
            for date in routineDates where date >= start { morningDone.insert(MindDays.day(date)) }
        }

        // The morning routine is planned from the first day it was done in these weeks (or from today once a
        // reminder is set), on the reminder's weekdays – every day without a reminder.
        let morning = RoutineStore.shared.morning
        let reminder = morning.reminder
        let planStart: String? = morningDone.min() ?? (reminder.isEnabled ? today : nil)
        func isPlanned(_ day: String, _ date: Date) -> Bool {
            guard !morning.activeSteps.isEmpty, let planStart, day >= planStart else { return false }
            guard reminder.isEnabled, !reminder.weekdays.isEmpty else { return true }
            return reminder.weekdays.contains(calendar.component(.weekday, from: date))
        }

        for record in checkIns {
            let day = MindDays.day(record.date)
            guard window.contains(day) else { continue }
            var input = perDay[day] ?? MindDayInput(day: day)
            input.checkIns.append(MindCheckInSignal(record.answers))
            perDay[day] = input
        }

        var days: [MindDayInput] = []
        var routines: [MindRoutineDay] = []
        for (date, day) in zip(dates, dayNames) {
            var input = perDay[day] ?? MindDayInput(day: day)
            if let signal = journal[day] {
                input.journalEntries += signal.entries
                input.journalMoods += signal.moods
                input.journalMeaning += signal.meaning
                input.gratitudeNotes += signal.gratitudeNotes
            }
            let done = morningDone.contains(day)
            input.routineDone = done
            input.routinePlanned = done || isPlanned(day, date)
            days.append(input)
            routines.append(MindRoutineDay(day: day, morningPlanned: input.routinePlanned, morningDone: done,
                                           prayersDone: prayers[day] ?? 0, incantationsDone: incantations[day] ?? 0))
        }

        let streak = digest.isLoaded
            ? digest.streak
            : Insights.currentStreak(days: Set(sessions.map(\.startedAt)), today: now, calendar: calendar)
        return Gathered(today: today, days: days, sessions: sessions, routines: routines, checkIns: checkIns,
                        settings: Self.settings(), streak: streak)
    }

    // MARK: - Pieces

    /// The score settings: the daily minutes goal (Settings, default 15) and whether goals are chosen.
    static func settings() -> MindScoreSettings {
        let minutes = UserDefaults.standard.double(forKey: Prefs.dailyGoalMinutes)
        return MindScoreSettings(dailyGoalMinutes: minutes > 0 ? minutes : 15, hasGoals: !UserGoal.saved.isEmpty)
    }

    /// Check-ins kept on this device, newest first.
    static func checkIns() -> [CheckInRecord] {
        let list = CheckInStore.history(from: UserDefaults.standard.data(forKey: CheckInStore.historyKey) ?? Data())
        return list.sorted { $0.date > $1.date }
    }

    /// Sessions since `start`, newest first, as plain values. Notes are never fetched; Health sources are left out;
    /// prayers and incantations of the person's own lists keep only a generic title and id.
    static func sessions(context: ModelContext, since start: Date) -> [MindSessionSummary] {
        var descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate<SessionLog> { $0.startedAt >= start },
                                                     sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.propertiesToFetch = [\.startedAt, \.durationSeconds, \.title, \.practiceExternalID, \.kindRaw,
                                        \.sourceRaw, \.moodBefore, \.moodAfter, \.completed]
        let logs = (try? context.fetch(descriptor)) ?? []
        var list: [MindSessionSummary] = []
        list.reserveCapacity(logs.count)
        for log in logs where !MariaExchange.healthSources.contains(log.sourceRaw.lowercased()) {
            list.append(summary(of: log))
        }
        return list
    }

    static func summary(of log: SessionLog) -> MindSessionSummary {
        var title = log.title
        var id = log.practiceExternalID
        if id.hasPrefix(prayerLogPrefix) {
            title = tr("Prayer", "Gebet")
            id = "routine.prayer"
        } else if id.hasPrefix(incantationLogPrefix) {
            title = tr("Incantation", "Incantation")
            id = "routine.incantation"
        }
        let seconds = log.durationSeconds.isFinite ? max(0, log.durationSeconds) : 0
        return MindSessionSummary(startedAt: log.startedAt, day: MindDays.day(log.startedAt), kindRaw: log.kindRaw,
                                  title: title, practiceID: id, minutes: (seconds / 6).rounded() / 10,
                                  moodBefore: min(5, max(0, log.moodBefore)), moodAfter: min(5, max(0, log.moodAfter)),
                                  completed: log.completed)
    }

    /// Kindness, compassion, gratitude, values, prayers (seed or own list) and incantations.
    static func isHeartPractice(id: String, kindRaw: String) -> Bool {
        heartPracticeIDs.contains(id) || kindRaw == PracticeKind.prayer.rawValue
            || id.hasPrefix(prayerLogPrefix) || id.hasPrefix(incantationLogPrefix)
    }

    /// Practices Maria may propose unasked (`SuggestionRule`), one per id, sorted by id.
    static func practices(context: ModelContext) -> [MindPracticeInfo] {
        var descriptor = FetchDescriptor<Practice>(sortBy: [SortDescriptor(\.createdAt)])
        descriptor.propertiesToFetch = [\.externalID, \.title, \.kindRaw, \.tagsRaw, \.durationSeconds, \.isArchived,
                                        \.isFavorite, \.isPinned, \.plannedAt, \.playCount, \.lastPlayedAt, \.sourceRaw,
                                        \.createdAt]
        let practices = (try? context.fetch(descriptor)) ?? []
        var seen = Set<String>()
        var list: [MindPracticeInfo] = []
        for practice in practices where !practice.isArchived && !practice.externalID.isEmpty {
            guard !seen.contains(practice.externalID), SuggestionRule.mayPropose(practice) else { continue }
            seen.insert(practice.externalID)
            let seconds = practice.durationSeconds.isFinite ? max(0, practice.durationSeconds) : 0
            list.append(MindPracticeInfo(id: practice.externalID, title: practice.title, kindRaw: practice.kindRaw,
                                         minutes: max(1, Int((seconds / 60).rounded())), tags: practice.tags))
        }
        return list.sorted { $0.id < $1.id }
    }

    /// The `UserGoal` raw values the person chose.
    static var chosenGoals: [String] { UserGoal.saved.map(\.rawValue) }

    /// Prayer or spiritual content is chosen, so the coach may bring it up.
    static var spiritualChosen: Bool { SuggestionRule.prayerChosen }
}
