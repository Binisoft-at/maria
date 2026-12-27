import Foundation

/// The routine's frame on the watch as a clock for the step on screen. It fills clockwise from 12 o'clock and is full
/// when the step reaches what it **should** take (its goal: the cold shower, the plank) or what it is **expected** to
/// take (your usual time for it from earlier runs, else Maria's estimate; a prayer or incantation part by part).
///
/// - Past a goal a second lap runs, as long as the goal. Your record sits on the frame as a mark until you pass it.
/// - Past an expected time the frame simply stays full – an estimate is no deadline.
/// - A Wim Hof round fills with its breaths and the recovery; the breath hold has no goal, so it has no ring.
public struct RoutineTimeRing: Equatable, Sendable {
    public enum Measure: Equatable, Sendable {
        /// Should: a goal in seconds; the record (0 = none) is marked on the frame.
        case goal(TimeInterval, record: TimeInterval)
        /// Expected: about this long.
        case expected(TimeInterval)
        /// Expected part by part (a prayer's parts, an incantation's recordings and lines): the ring keeps to the part
        /// on screen – it jumps ahead when you move on early and waits at the end of the part when it takes longer.
        case parts([TimeInterval], current: Int)
    }

    /// 0 … 1: the first lap, from the start (12 o'clock) to the goal or the expected end.
    public var fraction: Double
    /// 0 … 1: the second lap past a goal (as long as the goal). Expected times have none.
    public var overtime: Double
    /// Where your record sits on the frame (0 … 1), nil without one or once you passed it.
    public var mark: Double?
    /// The record lies on the second lap (past the goal).
    public var markOnSecondLap: Bool
    /// Measured against a goal (should) rather than an estimate (expected).
    public var isGoal: Bool

    public init(fraction: Double = 0, overtime: Double = 0, mark: Double? = nil, markOnSecondLap: Bool = false, isGoal: Bool = false) {
        self.fraction = fraction
        self.overtime = overtime
        self.mark = mark
        self.markOnSecondLap = markOnSecondLap
        self.isGoal = isGoal
    }

    public static let empty = RoutineTimeRing()

    /// The ring `elapsed` seconds into the step.
    public static func at(_ measure: Measure, elapsed: TimeInterval) -> RoutineTimeRing {
        let e = elapsed.isFinite ? max(0, elapsed) : 0
        switch measure {
        case .goal(let goal, let record):
            guard goal.isFinite, goal >= 1 else { return empty }
            var ring = RoutineTimeRing(fraction: min(1, e / goal), isGoal: true)
            if e > goal { ring.overtime = min(1, (e - goal) / goal) }
            if record.isFinite, record > 0, record > e {
                if record <= goal {
                    ring.mark = record / goal
                } else if record <= goal * 2 {
                    ring.mark = (record - goal) / goal
                    ring.markOnSecondLap = true
                }
            }
            return ring
        case .expected(let expected):
            guard expected.isFinite, expected >= 1 else { return empty }
            return RoutineTimeRing(fraction: min(1, e / expected))
        case .parts(let durations, let current):
            let parts = durations.map { $0.isFinite ? max(1, $0) : 1 }
            let total = parts.reduce(0, +)
            guard !parts.isEmpty, total >= 1 else { return empty }
            let i = min(max(0, current), parts.count - 1)
            let before = parts[..<i].reduce(0, +)
            let through = before + parts[i]
            return RoutineTimeRing(fraction: min(through, max(before, e)) / total)
        }
    }

    /// How long each step usually takes you: the median of its last `last` finished runs (at least 5 seconds each),
    /// by step id. Steps you never finished are missing – the estimate stands in for them.
    public static func usualSeconds(_ runs: [RoutineRun], last: Int = 7) -> [String: TimeInterval] {
        var times: [String: [TimeInterval]] = [:]
        for run in runs.sorted(by: { $0.startedAt < $1.startedAt }) {
            for result in run.steps where result.status == .done && result.seconds.isFinite && result.seconds >= 5 {
                times[result.stepID, default: []].append(result.seconds)
            }
        }
        return times.compactMapValues { all in
            let recent = Array(all.suffix(max(1, last))).sorted()
            guard !recent.isEmpty else { return nil }
            let mid = recent.count / 2
            return recent.count % 2 == 0 ? (recent[mid - 1] + recent[mid]) / 2 : recent[mid]
        }
    }
}
