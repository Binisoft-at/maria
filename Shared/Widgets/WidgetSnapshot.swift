import Foundation
import MariaCore

/// What Maria's widgets, complications and controls show. The iPhone and the watch app write it into a shared keychain group
/// (`WidgetSnapshotStore`); the widget extensions only read it – they have no SwiftData store of their own.
///
/// Only titles, counts and days: never prayer or affirmation text, never health values. Decoding tolerates missing
/// keys (the iPhone and the watch can run different versions), so new fields are added with a default and decoded
/// with `decodeIfPresent`.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// Days in a row that stay right without the app: the count holds while its last day is today or yesterday.
    struct DayStreak: Codable, Equatable, Sendable {
        var count: Int = 0
        /// Start of the newest day that counts (never after the day the snapshot was written).
        var lastDay: Date?

        /// Done on that day.
        func isDone(on date: Date, calendar: Calendar = .current) -> Bool {
            guard let lastDay else { return false }
            return calendar.isDate(lastDay, inSameDayAs: date)
        }

        /// The streak as it stands on that day – 0 once a day was missed, also when the app hasn't run since.
        func current(on date: Date, calendar: Calendar = .current) -> Int {
            guard let lastDay, count > 0 else { return 0 }
            let today = calendar.startOfDay(for: date)
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }
            let day = calendar.startOfDay(for: lastDay)
            return day >= yesterday && day <= today ? count : 0
        }

        /// The one that knows more: the later last day, then the longer count.
        static func newer(_ a: DayStreak, _ b: DayStreak) -> DayStreak {
            (a.lastDay ?? .distantPast, a.count) >= (b.lastDay ?? .distantPast, b.count) ? a : b
        }
    }

    /// The morning routine, a prayer or an incantation of your lists.
    struct Ritual: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var title: String
        var symbol: String
        /// About how long it takes.
        var seconds: Double = 0
        var stepCount: Int = 0
        /// The first steps' symbols (morning routine).
        var stepSymbols: [String] = []
        var streak = DayStreak()
    }

    /// The practice of the newest journal entry (not a routine).
    struct LastPractice: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var symbol: String
        /// `Palette` raw value.
        var palette: String
        var seconds: Double = 0
    }

    /// The morning routine's reminder.
    struct ReminderTime: Codable, Equatable, Sendable {
        var hour: Int
        var minute: Int
        /// 1 = Sunday … 7 = Saturday; empty = every day.
        var weekdays: [Int] = []

        /// The first reminder after `date` (within a week).
        func next(after date: Date, calendar: Calendar = .current) -> Date? {
            let start = calendar.startOfDay(for: date)
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                      let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { continue }
                guard time > date else { continue }
                if weekdays.isEmpty || weekdays.contains(calendar.component(.weekday, from: time)) { return time }
            }
            return nil
        }

        /// The reminder on that day, nil when it doesn't ring that day.
        func time(on date: Date, calendar: Calendar = .current) -> Date? {
            guard let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.startOfDay(for: date)) else {
                return nil
            }
            if weekdays.isEmpty || weekdays.contains(calendar.component(.weekday, from: time)) { return time }
            return nil
        }
    }

    var version = 1
    var writtenAt = Date()
    /// `AppLanguage` raw value – the extensions have their own defaults and follow the app through this.
    var language = "en"
    var goalMinutes = 15
    /// The day `todaySeconds` belongs to.
    var minutesDay: Date?
    /// Every session of that day (the same rule as Today's rhythm strip).
    var todaySeconds = 0.0
    /// Days in a row with any session.
    var practice = DayStreak()
    /// nil while the morning routine has no active step.
    var morning: Ritual?
    var reminder: ReminderTime?
    /// Your prayer list and incantations, in list order (at most `WidgetSnapshotBuilder.maxRituals` each).
    var prayers: [Ritual] = []
    var incantations: [Ritual] = []
    var last: LastPractice?
    var lastAt: Date?

    // MARK: Reading

    var appLanguage: AppLanguage { AppLanguage(rawValue: language) ?? .en }

    var locale: Locale { appLanguage.locale }

    /// Mindful minutes on that day (0 once the day the minutes belong to has passed).
    func minutes(on date: Date, calendar: Calendar = .current) -> Int {
        guard let minutesDay, calendar.isDate(minutesDay, inSameDayAs: date) else { return 0 }
        return Int(max(0, todaySeconds) / 60)
    }

    /// The first prayer of the list not done on that day.
    func nextPrayer(on date: Date, calendar: Calendar = .current) -> Ritual? {
        prayers.first { !$0.streak.isDone(on: date, calendar: calendar) }
    }

    /// The morning routine is done on that day.
    func morningDone(on date: Date, calendar: Calendar = .current) -> Bool {
        morning?.streak.isDone(on: date, calendar: calendar) ?? false
    }

    /// Equal apart from when it was written – nothing for the widgets to redraw.
    func sameContent(as other: WidgetSnapshot) -> Bool {
        var a = self
        var b = other
        a.writtenAt = .distantPast
        b.writtenAt = .distantPast
        return a == b
    }

    /// What the watch's complications need to hear about right away (the iPhone sends it when this changes).
    var watchDigest: String {
        func part(_ streak: DayStreak) -> String {
            "\(streak.count)@\(Int(streak.lastDay?.timeIntervalSinceReferenceDate ?? 0))"
        }
        var parts = ["l:\(language)", "g:\(goalMinutes)", "p:" + part(practice)]
        if let morning { parts.append("m:" + part(morning.streak) + "#\(morning.stepCount)") }
        parts += prayers.map { "r:\($0.id)=" + part($0.streak) }
        parts += incantations.map { "i:\($0.id)=" + part($0.streak) }
        // Minutes in steps of five: a whole day of short sessions stays within the watch's daily budget.
        parts.append("t:\(Int(minutesDay?.timeIntervalSinceReferenceDate ?? 0)):\(Int(todaySeconds / 300))")
        return parts.joined(separator: "|")
    }

    // MARK: Watch

    /// The watch's own snapshot with what the iPhone knows (sent over WatchConnectivity): the iPhone often logs a
    /// routine before CloudKit brings it to the watch. Streaks: the newer one; minutes: the larger of the same day.
    func merged(withPhone phone: WidgetSnapshot, calendar: Calendar = .current) -> WidgetSnapshot {
        var result = self
        result.practice = DayStreak.newer(practice, phone.practice)
        if var own = morning {
            if let other = phone.morning { own.streak = DayStreak.newer(own.streak, other.streak) }
            result.morning = own
        } else {
            result.morning = phone.morning
        }
        func merge(_ own: [Ritual], _ other: [Ritual]) -> [Ritual] {
            guard !own.isEmpty else { return other }
            return own.map { ritual in
                guard let match = other.first(where: { $0.id == ritual.id }) else { return ritual }
                var copy = ritual
                copy.streak = DayStreak.newer(ritual.streak, match.streak)
                return copy
            }
        }
        result.prayers = merge(prayers, phone.prayers)
        result.incantations = merge(incantations, phone.incantations)
        if result.reminder == nil { result.reminder = phone.reminder }
        switch (minutesDay, phone.minutesDay) {
        case let (own?, other?) where calendar.isDate(own, inSameDayAs: other):
            result.todaySeconds = max(todaySeconds, phone.todaySeconds)
        case let (own?, other?) where other > own:
            result.minutesDay = other
            result.todaySeconds = phone.todaySeconds
        case (nil, _?):
            result.minutesDay = phone.minutesDay
            result.todaySeconds = phone.todaySeconds
        default:
            break
        }
        if let otherAt = phone.lastAt, otherAt > (lastAt ?? .distantPast), let other = phone.last {
            result.last = other
            result.lastAt = otherAt
        }
        return result
    }

    // MARK: Previews

    /// Made-up content for the widget gallery's placeholders (no data of the person).
    static func preview(now: Date = Date(), calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var snapshot = WidgetSnapshot()
        snapshot.language = AppLanguage.current.rawValue
        snapshot.minutesDay = today
        snapshot.todaySeconds = 9 * 60
        snapshot.practice = DayStreak(count: 5, lastDay: today)
        snapshot.morning = Ritual(id: Routine.morningID, title: tr("Morning routine", "Morgenroutine"), symbol: "sunrise.fill",
                                  seconds: 25 * 60, stepCount: 7,
                                  stepSymbols: ["drop.fill", "shower.fill", "mouth.fill", "figure.core.training", "wind", "hands.sparkles"],
                                  streak: DayStreak(count: 12, lastDay: yesterday))
        snapshot.reminder = ReminderTime(hour: 6, minute: 30)
        snapshot.prayers = [
            Ritual(id: "preview-1", title: tr("Morning prayer", "Morgengebet"), symbol: "hands.sparkles", seconds: 300, stepCount: 1,
                   streak: DayStreak(count: 4, lastDay: today)),
            Ritual(id: "preview-2", title: tr("Evening prayer", "Abendgebet"), symbol: "hands.sparkles", seconds: 240, stepCount: 1,
                   streak: DayStreak(count: 3, lastDay: yesterday)),
        ]
        snapshot.last = LastPractice(id: "box-breathing", title: tr("Box breathing", "Box-Atmung"), symbol: "wind",
                                     palette: Palette.ocean.rawValue, seconds: 240)
        snapshot.lastAt = now
        return snapshot
    }

    // MARK: Extensions

    /// In a widget extension: its own texts follow the app's language (the extension has its own defaults).
    /// `tr()` follows at once, the string catalog from the extension's next start. Never call this in the app.
    func adoptLanguageInExtension() {
        guard let wanted = AppLanguage(rawValue: language) else { return }
        if AppLanguage.chosen != wanted { AppLanguage.chosen = wanted }
        let defaults = UserDefaults.standard
        if (defaults.array(forKey: "AppleLanguages") as? [String])?.first != wanted.rawValue {
            defaults.set([wanted.rawValue], forKey: "AppleLanguages")
        }
    }
}

// MARK: - Tolerant decoding (in extensions, so the memberwise initializers stay)

extension WidgetSnapshot.DayStreak {
    private enum Keys: String, CodingKey { case count, lastDay }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
        lastDay = try? c.decodeIfPresent(Date.self, forKey: .lastDay)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(count, forKey: .count)
        try c.encodeIfPresent(lastDay, forKey: .lastDay)
    }
}

extension WidgetSnapshot.Ritual {
    private enum Keys: String, CodingKey { case id, title, symbol, seconds, stepCount, stepSymbols, streak }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? "sparkles"
        seconds = (try? c.decodeIfPresent(Double.self, forKey: .seconds)) ?? 0
        stepCount = (try? c.decodeIfPresent(Int.self, forKey: .stepCount)) ?? 0
        stepSymbols = (try? c.decodeIfPresent([String].self, forKey: .stepSymbols)) ?? []
        streak = (try? c.decodeIfPresent(WidgetSnapshot.DayStreak.self, forKey: .streak)) ?? WidgetSnapshot.DayStreak()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(seconds, forKey: .seconds)
        try c.encode(stepCount, forKey: .stepCount)
        try c.encode(stepSymbols, forKey: .stepSymbols)
        try c.encode(streak, forKey: .streak)
    }
}

extension WidgetSnapshot.LastPractice {
    private enum Keys: String, CodingKey { case id, title, symbol, palette, seconds }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? "sparkles"
        palette = (try? c.decodeIfPresent(String.self, forKey: .palette)) ?? Palette.dusk.rawValue
        seconds = (try? c.decodeIfPresent(Double.self, forKey: .seconds)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(palette, forKey: .palette)
        try c.encode(seconds, forKey: .seconds)
    }
}

extension WidgetSnapshot.ReminderTime {
    private enum Keys: String, CodingKey { case hour, minute, weekdays }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        hour = (try? c.decodeIfPresent(Int.self, forKey: .hour)) ?? 6
        minute = (try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? 30
        weekdays = (try? c.decodeIfPresent([Int].self, forKey: .weekdays)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(hour, forKey: .hour)
        try c.encode(minute, forKey: .minute)
        try c.encode(weekdays, forKey: .weekdays)
    }
}

extension WidgetSnapshot {
    private enum Keys: String, CodingKey {
        case version, writtenAt, language, goalMinutes, minutesDay, todaySeconds, practice, morning, reminder
        case prayers, incantations, last, lastAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        self.init()
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        writtenAt = (try? c.decodeIfPresent(Date.self, forKey: .writtenAt)) ?? .distantPast
        language = (try? c.decodeIfPresent(String.self, forKey: .language)) ?? "en"
        goalMinutes = (try? c.decodeIfPresent(Int.self, forKey: .goalMinutes)) ?? 15
        minutesDay = try? c.decodeIfPresent(Date.self, forKey: .minutesDay)
        todaySeconds = (try? c.decodeIfPresent(Double.self, forKey: .todaySeconds)) ?? 0
        practice = (try? c.decodeIfPresent(DayStreak.self, forKey: .practice)) ?? DayStreak()
        morning = try? c.decodeIfPresent(Ritual.self, forKey: .morning)
        reminder = try? c.decodeIfPresent(ReminderTime.self, forKey: .reminder)
        prayers = (try? c.decodeIfPresent([Ritual].self, forKey: .prayers)) ?? []
        incantations = (try? c.decodeIfPresent([Ritual].self, forKey: .incantations)) ?? []
        last = try? c.decodeIfPresent(LastPractice.self, forKey: .last)
        lastAt = try? c.decodeIfPresent(Date.self, forKey: .lastAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(version, forKey: .version)
        try c.encode(writtenAt, forKey: .writtenAt)
        try c.encode(language, forKey: .language)
        try c.encode(goalMinutes, forKey: .goalMinutes)
        try c.encodeIfPresent(minutesDay, forKey: .minutesDay)
        try c.encode(todaySeconds, forKey: .todaySeconds)
        try c.encode(practice, forKey: .practice)
        try c.encodeIfPresent(morning, forKey: .morning)
        try c.encodeIfPresent(reminder, forKey: .reminder)
        try c.encode(prayers, forKey: .prayers)
        try c.encode(incantations, forKey: .incantations)
        try c.encodeIfPresent(last, forKey: .last)
        try c.encodeIfPresent(lastAt, forKey: .lastAt)
    }
}
