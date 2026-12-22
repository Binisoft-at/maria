import Foundation

/// One moment before a timer's or a challenge's goal (the cold shower, the plank): what you hear and feel, so you
/// know how many seconds are left without looking – under the shower, with the wrist down or the screen dark.
public struct GoalCountdownCue: Equatable, Sendable {
    public enum Haptic: Equatable, Sendable {
        /// Every 10 seconds: a falling double tap.
        case tenMark
        /// 10 seconds left: a notification tap.
        case lastTen
        /// One firm tap a second in the last five.
        case second
    }

    /// Seconds since the step started.
    public let at: TimeInterval
    /// Whole seconds left to the goal.
    public let left: Int
    /// What Maria says (with the voice off the counts become short beeps).
    public let text: String?
    public let haptic: Haptic
    /// A soft tick sound (every 10 seconds) – it plays with the voice off too.
    public let ticks: Bool

    public init(at: TimeInterval, left: Int, text: String?, haptic: Haptic, ticks: Bool) {
        self.at = at
        self.left = left
        self.text = text
        self.haptic = haptic
        self.ticks = ticks
    }
}

/// The countdown before a goal: a soft tick and a haptic every 10 seconds, the time left at every full minute (and
/// every `every` seconds, as the step asks), at 30 and 20 seconds, "10", then 5 – 4 – 3 – 2 – 1. The goal itself
/// (bowl, "Done!", success haptic) and the time past it come from `RoutineCues`.
public enum GoalCountdown {
    public static func cues(target: Int, every: Int) -> [GoalCountdownCue] {
        guard target > 1 else { return [] }
        // Time announcements no closer than 10 seconds; a step without announcements still counts the end.
        let spacing = every > 0 ? max(10, every) : 0
        var cues: [GoalCountdownCue] = []
        for left in stride(from: target - 1, through: 1, by: -1) {
            let at = TimeInterval(target - left)
            if left <= 5 {
                // The same words as the iPhone's countdown (`RoutineCountdown`), so one set of voice clips serves both.
                cues.append(GoalCountdownCue(at: at, left: left, text: RoutineCountdown.countWord(left), haptic: .second, ticks: false))
            } else if left == 10 {
                cues.append(GoalCountdownCue(at: at, left: left, text: RoutineSpeech.remaining(10), haptic: .lastTen, ticks: false))
            } else if left % 10 == 0 {
                let speaks = spacing > 0 && (left % 60 == 0 || left == 30 || left == 20 || left % spacing == 0)
                cues.append(GoalCountdownCue(at: at, left: left, text: speaks ? RoutineSpeech.remaining(left) : nil,
                                             haptic: .tenMark, ticks: true))
            }
        }
        return cues
    }

    /// Every line the countdown can say for these goals – the iPhone makes them as voice clips (`RoutinePhrases`),
    /// so the watch says them in the same voice as the rest of the routine.
    public static func phrases(targets: [Int], every: Int) -> [String] {
        var out: [String] = []
        for target in targets {
            for text in cues(target: target, every: every).compactMap(\.text) where !out.contains(text) {
                out.append(text)
            }
        }
        return out
    }
}
