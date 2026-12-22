import Foundation

/// Streaks and totals computed from (date, seconds) pairs – shared by app and watch.
public enum Insights {
    public static func dailyTotals(_ sessions: [(date: Date, seconds: Double)], calendar: Calendar = .current) -> [Date: Double] {
        var totals: [Date: Double] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            totals[day, default: 0] += session.seconds
        }
        return totals
    }

    /// Consecutive days with practice, ending today (or yesterday if today is still open).
    ///
    /// Walks the dates newest first and stops at the first gap, so only the days of the streak need a calendar
    /// lookup – views ask for the streak on every render and the journal can hold years of sessions.
    public static func currentStreak(days: Set<Date>, today: Date = Date(), calendar: Calendar = .current) -> Int {
        let todayStart = calendar.startOfDay(for: today)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayStart) else { return 0 }
        func dayBefore(_ day: Date) -> Date? {
            calendar.date(byAdding: .day, value: -1, to: day).map { calendar.startOfDay(for: $0) }
        }
        var streak = 0
        // The day that would continue the streak.
        var next = todayStart
        for date in days.sorted(by: >) where date < tomorrow {
            let day = calendar.startOfDay(for: date)
            // Another session on a day that already counts.
            if day > next { continue }
            if day < next {
                // Nothing today yet: the streak may still end yesterday.
                guard streak == 0, next == todayStart, let yesterday = dayBefore(todayStart), day == yesterday else { break }
                next = yesterday
            }
            streak += 1
            guard let previous = dayBefore(next) else { break }
            next = previous
        }
        return streak
    }

    public static func longestStreak(days: Set<Date>, calendar: Calendar = .current) -> Int {
        let sorted = Set(days.map { calendar.startOfDay(for: $0) }).sorted()
        var best = 0
        var current = 0
        var previous: Date?
        for day in sorted {
            if let p = previous, let next = calendar.date(byAdding: .day, value: 1, to: p), calendar.isDate(next, inSameDayAs: day) {
                current += 1
            } else {
                current = 1
            }
            best = max(best, current)
            previous = day
        }
        return best
    }

    /// The last `count` days (oldest first) with their totals, zero-filled.
    public static func series(_ totals: [Date: Double], days count: Int, endingAt end: Date = Date(), calendar: Calendar = .current) -> [(day: Date, seconds: Double)] {
        guard count > 0 else { return [] }
        let last = calendar.startOfDay(for: end)
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: last) else { return nil }
            return (day, totals[day] ?? 0)
        }
    }
}

/// Time-of-day moments used for greetings and suggestions.
public enum DayMoment: String, CaseIterable, Sendable {
    case earlyMorning, morning, midday, afternoon, evening, night

    public init(date: Date = Date(), calendar: Calendar = .current) {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 4..<7: self = .earlyMorning
        case 7..<11: self = .morning
        case 11..<14: self = .midday
        case 14..<18: self = .afternoon
        case 18..<22: self = .evening
        default: self = .night
        }
    }

    public var greeting: String {
        switch self {
        case .earlyMorning: return tr("Early light", "Frühes Licht")
        case .morning: return tr("Good morning", "Guten Morgen")
        case .midday: return tr("Good day", "Guten Tag")
        case .afternoon: return tr("Good afternoon", "Schönen Nachmittag")
        case .evening: return tr("Good evening", "Guten Abend")
        case .night: return tr("Quiet night", "Ruhige Nacht")
        }
    }

    public var invitation: String {
        switch self {
        case .earlyMorning: return tr("Arrive before the day does.", "Komm an, bevor der Tag beginnt.")
        case .morning: return tr("Set the tone for today.", "Stimm dich auf den Tag ein.")
        case .midday: return tr("A pause between work blocks?", "Eine Pause zwischen zwei Arbeitsblöcken?")
        case .afternoon: return tr("Recharge – nothing to prove.", "Auftanken – du musst nichts beweisen.")
        case .evening: return tr("Let the day settle.", "Lass den Tag zur Ruhe kommen.")
        case .night: return tr("Soften into sleep.", "Gleite sanft in den Schlaf.")
        }
    }

    /// Practice kinds that fit this moment, best first. Never `.prayer`: faith content is only suggested when someone
    /// chose it (the app adds prayer back for the evening and early morning when the prayer goal is set).
    public var suggestedKinds: [PracticeKind] {
        switch self {
        case .earlyMorning: return [.meditation, .mindfulness, .breathing]
        case .morning: return [.mindfulness, .breathing, .meditation, .focus, .visualization]
        case .midday: return [.breakProtocol, .breathing, .movement]
        case .afternoon: return [.breakProtocol, .breathing, .anchor, .movement]
        case .evening: return [.bodyScan, .meditation, .breathing, .sleep]
        case .night: return [.sleep, .bodyScan, .breathing]
        }
    }

    public var palette: Palette {
        switch self {
        case .earlyMorning: return .dawn
        case .morning: return .mist
        case .midday: return .ocean
        case .afternoon: return .stillwater
        case .evening: return .dusk
        case .night: return .night
        }
    }
}

/// Pomodoro-style work/break cycle: 50 min work → short break, every 2nd block → long break.
public struct FocusCycle: Codable, Hashable, Sendable {
    public var workMinutes: Int
    public var blocksBeforeLongBreak: Int
    public var shortBreakPracticeID: String
    public var longBreakPracticeID: String

    public init(workMinutes: Int = 50, blocksBeforeLongBreak: Int = 2, shortBreakPracticeID: String = "ultra-rest-short", longBreakPracticeID: String = "ultra-rest-long") {
        self.workMinutes = workMinutes
        self.blocksBeforeLongBreak = max(1, blocksBeforeLongBreak)
        self.shortBreakPracticeID = shortBreakPracticeID
        self.longBreakPracticeID = longBreakPracticeID
    }

    /// Which break follows the given (1-based) completed block.
    public func breakPracticeID(afterBlock block: Int) -> String {
        block > 0 && block % blocksBeforeLongBreak == 0 ? longBreakPracticeID : shortBreakPracticeID
    }

    public func isLongBreak(afterBlock block: Int) -> Bool {
        block > 0 && block % blocksBeforeLongBreak == 0
    }
}
