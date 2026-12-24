import Foundation

// CONTRACT STUB – the score agent replaces the bodies; keep the signatures.

/// Works out the Mind and Soul score on the device. Pure and deterministic: same input, same numbers on
/// every device. Never reads Apple Health.
public enum MindScoreEngine {
    /// The score of a day looks at the seven days that end on it.
    public static let windowDays = 7

    /// Mind and Soul for `day`. `days` may be in any order and may have gaps; `weekly` holds all checks.
    public static func report(for day: String, days: [MindDayInput], weekly: [MindWeeklyCheck],
                              settings: MindScoreSettings) -> MindScoreReport {
        MindScoreReport(day: day, mind: MindScore(side: .mind, value: nil, coverage: 0, components: []),
                        soul: MindScore(side: .soul, value: nil, coverage: 0, components: []))
    }

    /// One report per day for the `count` days ending on `day`, oldest first.
    public static func history(endingOn day: String, count: Int, days: [MindDayInput], weekly: [MindWeeklyCheck],
                               settings: MindScoreSettings) -> [MindScoreReport] {
        MindDays.window(endingOn: day, count: count).map { report(for: $0, days: days, weekly: weekly, settings: settings) }
    }

    /// Change of `side` against seven days earlier, from a history that ends today. Nil when either value is missing.
    public static func trend(_ history: [MindScoreReport], side: MindSide) -> Int? { nil }
}
