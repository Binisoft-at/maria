import Foundation
import SwiftData
import MariaCore

/// A recurring nudge to do a practice at a time of day.
@Model
final class Reminder {
    var uuid: UUID = UUID()
    var title: String = ""
    var practiceExternalID: String = ""
    var weekdaysRaw: String = ""
    var hour: Int = 8
    var minute: Int = 0
    var isEnabled: Bool = true
    var createdAt: Date = Date()

    init(spec: ReminderSpec) {
        self.uuid = UUID()
        self.createdAt = Date()
        apply(spec)
    }

    func apply(_ spec: ReminderSpec) {
        title = spec.title
        practiceExternalID = spec.practiceID
        weekdays = spec.weekdays
        hour = spec.hour
        minute = spec.minute
    }

    /// 1 = Sunday … 7 = Saturday. Empty = every day.
    var weekdays: [Int] {
        get { weekdaysRaw.split(separator: ",").compactMap { Int($0) }.sorted() }
        set { weekdaysRaw = newValue.sorted().map(String.init).joined(separator: ",") }
    }

    var spec: ReminderSpec {
        ReminderSpec(practiceID: practiceExternalID, title: title, weekdays: weekdays, hour: hour, minute: minute)
    }

    var timeText: String { String(format: "%02d:%02d", hour, minute) }

    var weekdayText: String {
        let days = weekdays
        if days.isEmpty { return String(localized: "Every day") }
        if days == [2, 3, 4, 5, 6] { return String(localized: "Weekdays") }
        if days == [1, 7] { return String(localized: "Weekends") }
        var calendar = Calendar.current
        calendar.locale = AppLanguage.current.locale
        let symbols = calendar.shortWeekdaySymbols
        return days.compactMap { $0 >= 1 && $0 <= 7 ? symbols[$0 - 1] : nil }.joined(separator: " ")
    }
}
