import Foundation
import MariaCore

/// One journal entry, as much as the widgets need (plain values: built off the main thread, no SwiftData here).
struct WidgetLogFact: Sendable {
    var startedAt: Date
    var seconds: Double
    var externalID: String
    var completed: Bool
    var title: String
    var kindRaw: String
}

/// Builds the widget snapshot from the journal and the routines – the same rules as Today: minutes and the streak
/// count every session (like the rhythm strip), a routine counts with a completed run (like the routine card).
enum WidgetSnapshotBuilder {
    /// Prayers and incantations kept per list.
    static let maxRituals = 8

    /// - Parameters:
    ///   - logs: the journal (any order).
    ///   - morning: the morning routine, resolved (linked prayers carry their length).
    ///   - lastPractice: symbol, palette and length of the newest non-routine entry (nil: from its kind).
    static func build(logs: [WidgetLogFact], morning: Routine?, prayers: [Routine], incantations: [Routine],
                      goalMinutes: Int, language: String, now: Date = Date(), calendar: Calendar = .current,
                      lastPractice: (WidgetLogFact) -> WidgetSnapshot.LastPractice? = { _ in nil }) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86_400)
        var allDays = Set<Date>()
        var todaySeconds = 0.0
        var routineDays: [String: Set<Date>] = [:]
        var newest: WidgetLogFact?
        for log in logs where log.startedAt < tomorrow {
            let day = calendar.startOfDay(for: log.startedAt)
            allDays.insert(day)
            if log.startedAt >= today { todaySeconds += max(0, log.seconds) }
            if log.externalID.hasPrefix("routine.") {
                if log.completed { routineDays[log.externalID, default: []].insert(day) }
            } else if newest.map({ log.startedAt > $0.startedAt }) ?? true {
                newest = log
            }
        }

        func streak(_ days: Set<Date>) -> WidgetSnapshot.DayStreak {
            let count = Insights.currentStreak(days: days, today: now, calendar: calendar)
            return WidgetSnapshot.DayStreak(count: count, lastDay: days.max())
        }

        func ritual(_ routine: Routine, symbol: String) -> WidgetSnapshot.Ritual {
            let steps = routine.activeSteps
            return WidgetSnapshot.Ritual(id: routine.id, title: routine.displayTitle, symbol: symbol,
                                         seconds: routine.estimatedSeconds, stepCount: steps.count,
                                         stepSymbols: steps.prefix(6).map(\.symbol),
                                         streak: streak(routineDays[routine.logID] ?? []))
        }

        var snapshot = WidgetSnapshot()
        snapshot.writtenAt = now
        snapshot.language = language
        snapshot.goalMinutes = max(1, goalMinutes)
        snapshot.minutesDay = today
        snapshot.todaySeconds = todaySeconds
        snapshot.practice = streak(allDays)
        if let morning, !morning.activeSteps.isEmpty {
            snapshot.morning = ritual(morning, symbol: "sunrise.fill")
            if morning.reminder.isEnabled {
                snapshot.reminder = WidgetSnapshot.ReminderTime(hour: morning.reminder.hour, minute: morning.reminder.minute,
                                                                weekdays: morning.reminder.weekdays)
            }
        }
        snapshot.prayers = prayers.prefix(maxRituals).map { ritual($0, symbol: $0.prayerStep?.symbol ?? "hands.sparkles") }
        snapshot.incantations = incantations.prefix(maxRituals).map { ritual($0, symbol: $0.audioStep?.symbol ?? "megaphone.fill") }
        if let newest {
            snapshot.last = lastPractice(newest) ?? fallbackPractice(newest)
            snapshot.lastAt = newest.startedAt
        }
        return snapshot
    }

    /// A journal entry without its practice in the library (a quick breath, a session logged by hand).
    static func fallbackPractice(_ log: WidgetLogFact) -> WidgetSnapshot.LastPractice {
        let kind = PracticeKind(rawValue: log.kindRaw) ?? .meditation
        let title = log.title.isEmpty ? kind.title : log.title
        return WidgetSnapshot.LastPractice(id: log.externalID, title: title, symbol: kind.symbol,
                                           palette: kind.defaultPalette.rawValue, seconds: log.seconds)
    }
}

/// When the widgets' timelines need an entry, and how relevant they are then (Smart Stack, StandBy).
enum WidgetSchedule {
    enum Kind: Sendable {
        /// The morning routine (and prayers).
        case ritual
        /// Mindful minutes and the streak.
        case rhythm
    }

    /// The hours `DayMoment` changes at.
    static let momentHours = [4, 7, 11, 14, 18, 22]

    /// Now, every midnight, every moment boundary and the morning window – the next 24 hours.
    static func dates(from now: Date, snapshot: WidgetSnapshot, calendar: Calendar = .current) -> [Date] {
        var dates: [Date] = [now]
        let end = now.addingTimeInterval(24 * 3600)
        let today = calendar.startOfDay(for: now)
        for offset in 0...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            dates.append(day)
            for hour in momentHours {
                if let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) { dates.append(date) }
            }
            if let window = morningWindow(on: day, snapshot: snapshot, calendar: calendar) {
                dates.append(window.lowerBound)
                dates.append(window.upperBound)
            }
        }
        return Set(dates.filter { $0 >= now && $0 <= end }).sorted()
    }

    /// When the morning routine matters: from half an hour before its reminder (or 5:00) for three and a half hours.
    static func morningWindow(on day: Date, snapshot: WidgetSnapshot, calendar: Calendar = .current) -> ClosedRange<Date>? {
        guard snapshot.morning != nil else { return nil }
        let start: Date
        if let reminder = snapshot.reminder {
            guard let time = reminder.time(on: day, calendar: calendar) else { return nil }
            start = time.addingTimeInterval(-30 * 60)
        } else {
            guard let five = calendar.date(bySettingHour: 5, minute: 0, second: 0, of: calendar.startOfDay(for: day)) else { return nil }
            start = five
        }
        return start...start.addingTimeInterval(3.5 * 3600)
    }

    /// Score (0…100) and how long it holds (0 = until the next entry).
    static func relevance(_ kind: Kind, snapshot: WidgetSnapshot, at date: Date, calendar: Calendar = .current) -> (score: Float, duration: TimeInterval) {
        switch kind {
        case .ritual:
            guard snapshot.morning != nil else { return (1, 0) }
            if snapshot.morningDone(on: date, calendar: calendar) { return (1, 0) }
            if let window = morningWindow(on: date, snapshot: snapshot, calendar: calendar), window.contains(date) {
                return (80, window.upperBound.timeIntervalSince(date))
            }
            return (10, 0)
        case .rhythm:
            let hour = calendar.component(.hour, from: date)
            if snapshot.minutes(on: date, calendar: calendar) < snapshot.goalMinutes, (18..<22).contains(hour) {
                return (40, 0)
            }
            return (5, 0)
        }
    }
}

/// Short texts the widgets and complications share (in the app's language through `tr`).
enum WidgetText {
    static func days(_ count: Int) -> String {
        count == 1 ? tr("1 day", "1 Tag") : tr("\(count) days", "\(count) Tage")
    }

    static func steps(_ count: Int) -> String {
        count == 1 ? tr("1 step", "1 Schritt") : tr("\(count) steps", "\(count) Schritte")
    }

    /// "≈ 25 min".
    static func about(_ seconds: Double) -> String {
        "≈ " + TimeCode.minutes(seconds)
    }

    static func minutesOfGoal(_ minutes: Int, _ goal: Int) -> String {
        tr("\(minutes) of \(goal) min", "\(minutes) von \(goal) Min.")
    }

    static func time(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }

    /// "Tomorrow 6:30", "Monday 6:30" or just "6:30" (today).
    static func dayAndTime(_ date: Date, from now: Date, locale: Locale, calendar: Calendar = .current) -> String {
        let clock = WidgetText.time(date, locale: locale)
        if calendar.isDate(date, inSameDayAs: now) { return clock }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return tr("Tomorrow", "Morgen") + " " + clock
        }
        return date.formatted(Date.FormatStyle().weekday(.wide).locale(locale)) + " " + clock
    }
}
