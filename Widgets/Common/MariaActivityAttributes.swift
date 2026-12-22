#if os(iOS)
import Foundation
import ActivityKit

/// The Live Activity of a running routine, prayer, incantation or practice (app + widget extension).
/// Titles and symbols only – never prayer text or affirmation lines.
struct MariaActivityAttributes: ActivityAttributes, Sendable {
    struct ContentState: Codable, Hashable, Sendable {
        /// The step (routine) or segment (practice) on now.
        var stepTitle: String
        var stepSymbol: String
        var stepIndex: Int
        var stepCount: Int
        /// When the shown time started counting (shifted by pauses); nil while the step waits for its start.
        var startedAt: Date?
        /// A countdown's end (timer, challenge, a practice's end); nil counts up from `startedAt`.
        var endsAt: Date?
        /// Paused since – the time stands still.
        var pausedAt: Date?
        var finished: Bool
        /// The step is a prayer (inside the morning routine): its title is private on the Lock Screen. Optional, so
        /// a state from an older build still decodes.
        var isPrivate: Bool? = nil

        init(stepTitle: String, stepSymbol: String, stepIndex: Int = 0, stepCount: Int = 1, startedAt: Date? = nil,
             endsAt: Date? = nil, pausedAt: Date? = nil, finished: Bool = false) {
            self.stepTitle = stepTitle
            self.stepSymbol = stepSymbol
            self.stepIndex = stepIndex
            self.stepCount = stepCount
            self.startedAt = startedAt
            self.endsAt = endsAt
            self.pausedAt = pausedAt
            self.finished = finished
        }

        /// The range for `Text(timerInterval:)`: a countdown to `endsAt`, otherwise a count-up from `startedAt`.
        var timerRange: (range: ClosedRange<Date>, countsDown: Bool)? {
            guard !finished, let start = startedAt else { return nil }
            if let end = endsAt, end > start { return (start...end, true) }
            return (start...start.addingTimeInterval(24 * 3600), false)
        }

        /// 0…1 of the countdown at `date` (or where it was paused); nil without a countdown.
        func timerFraction(at date: Date = Date()) -> Double? {
            if finished { return 1 }
            guard let start = startedAt, let end = endsAt, end > start else { return nil }
            let now = pausedAt ?? date
            return min(1, max(0, now.timeIntervalSince(start) / end.timeIntervalSince(start)))
        }

        /// 0…1 of the steps: those done plus the running countdown.
        func stepFraction(at date: Date = Date()) -> Double {
            if finished { return 1 }
            let count = Double(max(1, stepCount))
            return min(1, (Double(min(max(0, stepIndex), stepCount)) + (timerFraction(at: date) ?? 0)) / count)
        }
    }

    /// "routine" (the morning routine), "prayer", "incantation" or "practice".
    var kind: String
    var title: String
    /// The routine's id, or the practice's.
    var routineID: String
    var symbol: String
    /// `Palette` raw value (practices).
    var palette: String
    /// A prayer practice: its titles are private on the Lock Screen (prayer routines are `kind` "prayer").
    /// Optional, so attributes from an older build still decode.
    var isPrivate: Bool? = nil

    var isPractice: Bool { kind == "practice" }

    /// The routine's or practice's own titles are private (a prayer): redacted while the device is locked.
    var hidesTitles: Bool { kind == "prayer" || isPrivate == true }
}
#endif
