import Foundation

// Time left without looking (cold shower, plank), and the order of a run – pure functions, the same on every device.

// MARK: - Time left, out loud

/// A moment of a timed step (a timer such as the cold shower, a challenge up to its goal) that tells you the time
/// left without looking: the time left spoken ("1 minute left", "30 seconds left", "10 seconds left"), a soft tick
/// every 10 seconds, the last five seconds counted ("5, 4, 3, 2, 1") and a distinct final bell. With the voice off
/// (or the step's spoken time off) the ticks, counts and the bell carry it, with haptics.
public struct RoutineTimeCue: Equatable, Sendable {
    public enum Signal: String, Sendable {
        /// A soft tick – every 10 seconds of time left.
        case tick
        /// The time left, spoken (a tick when there is no voice).
        case announce
        /// One of the last seconds: the number is spoken – or a brighter chime without the voice.
        case count
        /// The goal: the final bell (and "Done!" or "Goal reached!").
        case finish
        /// A timer that keeps counting past its goal: the time so far.
        case beyond
        /// A challenge past its goal: fire and motivation.
        case fire
    }

    /// Seconds since the step started.
    public var at: TimeInterval
    /// Whole seconds left to the goal at this moment (negative past it).
    public var remaining: Int
    /// Spoken, if anything.
    public var text: String?
    public var signal: Signal
    /// The timer ends itself here.
    public var finishes: Bool

    public init(at: TimeInterval, remaining: Int, text: String?, signal: Signal, finishes: Bool = false) {
        self.at = at
        self.remaining = remaining
        self.text = text
        self.signal = signal
        self.finishes = finishes
    }
}

public enum RoutineCountdown {
    /// The last seconds that are counted one by one.
    public static let countFrom = 5
    /// A soft tick every … seconds of time left.
    public static let tickEvery = 10
    /// The last seconds the screen marks once a second.
    public static let finalStretch = 10

    /// "Five" / "Fünf" – a number as the voice says it in the last seconds.
    public static func countWord(_ n: Int) -> String {
        let word = AppLanguage.current.numberWord(n)
        return word.prefix(1).uppercased() + String(word.dropFirst())
    }

    /// The seconds left that are spoken, largest first: every `every` seconds (from 20 seconds left up), always
    /// "30 seconds left" for a step longer than 40 seconds and "10 seconds left" for one longer than 15 seconds.
    /// `every` 0 = the step's time is not spoken.
    public static func announcementMarks(target: Int, every: Int) -> [Int] {
        guard every > 0, target > 0 else { return [] }
        var marks = Set<Int>()
        var left = every
        while left < target {
            if left >= 20 { marks.insert(left) }
            left += every
        }
        if target > 40 { marks.insert(30) }
        if target > 15 { marks.insert(10) }
        return marks.sorted(by: >)
    }

    /// Everything a timed step plays, in order: ticks, the time left, the counted last seconds, the goal – and past
    /// it (a timer without auto-finish, a challenge) the time so far.
    public static func cues(target: Int, every: Int, kind: RoutineStepKind, autoFinish: Bool, limit: Int? = nil) -> [RoutineTimeCue] {
        let goal = max(1, target)
        let spoken = every > 0
        let marks = Set(announcementMarks(target: goal, every: every))
        let counted = min(countFrom, goal - 1)
        var cues: [RoutineTimeCue] = []
        var left = goal - 1
        while left >= 1 {
            let at = TimeInterval(goal - left)
            if left <= counted {
                cues.append(RoutineTimeCue(at: at, remaining: left, text: spoken ? countWord(left) : nil, signal: .count))
            } else if marks.contains(left) {
                cues.append(RoutineTimeCue(at: at, remaining: left, text: RoutineSpeech.remaining(left), signal: .announce))
            } else if left % tickEvery == 0 {
                cues.append(RoutineTimeCue(at: at, remaining: left, text: nil, signal: .tick))
            }
            left -= 1
        }
        let end = TimeInterval(goal)
        switch kind {
        case .challenge:
            cues.append(RoutineTimeCue(at: end, remaining: 0, text: RoutineSpeech.goal, signal: .finish))
            cues += RoutineCues.challenge(target: goal, every: every, limit: limit)
                .filter { $0.at > end }
                .map { RoutineTimeCue(at: $0.at, remaining: goal - Int($0.at), text: $0.text, signal: .fire) }
        default:
            cues.append(RoutineTimeCue(at: end, remaining: 0, text: RoutineSpeech.done, signal: .finish, finishes: autoFinish))
            if !autoFinish {
                cues += RoutineCues.timer(target: goal, every: every, autoFinish: false, limit: limit)
                    .filter { $0.at > end }
                    .map { RoutineTimeCue(at: $0.at, remaining: goal - Int($0.at), text: $0.text, signal: .beyond) }
            }
        }
        return cues
    }

    /// The cues of a timer or challenge step (`target`: a timer's picked length).
    public static func cues(for step: RoutineStep, target: Int? = nil) -> [RoutineTimeCue] {
        cues(target: max(1, target ?? step.seconds), every: step.cueEvery, kind: step.kind, autoFinish: step.autoFinish)
    }

    /// Every line these cues can say for a step (all of a timer's quick lengths) – for the voice clips.
    public static func phrases(for step: RoutineStep) -> [String] {
        guard step.hasTarget else { return [] }
        let targets = step.kind == .timer ? Set([step.seconds] + step.quickSeconds).filter { $0 > 0 }.sorted() : [max(1, step.seconds)]
        var out: [String] = []
        for target in targets {
            let limit = target + (step.kind == .timer ? 300 : 600)
            for cue in cues(target: target, every: step.cueEvery, kind: step.kind, autoFinish: step.autoFinish, limit: limit) {
                if let text = cue.text, !out.contains(text) { out.append(text) }
            }
        }
        return out
    }
}

// MARK: - The order of a run

/// Going back and changing the order while a routine runs: which step comes next, and moving the steps still ahead.
public enum RoutineFlow {
    /// The step to go on with after `index`: the next one without a result – or, when every later step has one, the
    /// first earlier one still open. nil = every step has a result (the routine is complete).
    public static func nextPending(after index: Int, finished: [Bool]) -> Int? {
        if let next = finished.indices.first(where: { $0 > index && !finished[$0] }) { return next }
        return finished.indices.first { $0 < index && !finished[$0] }
    }

    /// The positions of the steps still ahead: after `current` and without a result.
    public static func upcoming(current: Int, finished: [Bool]) -> [Int] {
        finished.indices.filter { $0 > current && !finished[$0] }
    }

    /// Moves steps among the ones still ahead (offsets and destination as in a list's move, counted within the steps
    /// ahead); finished steps and the current one keep their places.
    public static func movingUpcoming<T>(_ items: [T], current: Int, finished: [Bool], from source: IndexSet, to destination: Int) -> [T] {
        let slots = upcoming(current: current, finished: finished).filter { items.indices.contains($0) }
        let pending = slots.map { items[$0] }
        let moving = source.filter { pending.indices.contains($0) }
        guard !moving.isEmpty else { return items }
        var rest: [T] = []
        for (offset, item) in pending.enumerated() where !moving.contains(offset) {
            rest.append(item)
        }
        let insertAt = max(0, min(rest.count, destination - moving.filter { $0 < destination }.count))
        rest.insert(contentsOf: moving.map { pending[$0] }, at: insertAt)
        var out = items
        for (slot, item) in zip(slots, rest) {
            out[slot] = item
        }
        return out
    }
}

extension Routine {
    /// The routine with the steps named in `ids` in that order; every other step (switched off, left out) keeps its
    /// place. Unknown ids are ignored.
    public func applyingOrder(_ ids: [String]) -> Routine {
        var byID: [String: RoutineStep] = [:]
        for step in steps where byID[step.id] == nil {
            byID[step.id] = step
        }
        var seen = Set<String>()
        let order = ids.filter { byID[$0] != nil && seen.insert($0).inserted }
        let named = Set(order)
        let slots = steps.indices.filter { named.contains(steps[$0].id) }
        guard slots.count == order.count else { return self }
        var copy = self
        for (slot, id) in zip(slots, order) {
            if let step = byID[id] { copy.steps[slot] = step }
        }
        return copy
    }
}
