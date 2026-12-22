#if os(iOS)
import Foundation
import ActivityKit
import MariaCore

/// The Live Activity of a running routine (morning routine, prayer, incantation) or practice: Lock Screen, Dynamic
/// Island and the Apple Watch's Smart Stack. One at a time. The models report each new step, pause and resume;
/// time runs by itself in the activity (`Text(timerInterval:)`), so there are no per-second updates.
///
/// Calls are cheap and idempotent: an update equal to what's shown is dropped. Never in screenshot, demo or
/// preview runs; nothing happens while Live Activities are off in Settings.
@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()

    /// Sessions (practices) show a Live Activity unless this device-local switch is off.
    static let sessionsKey = "liveActivity.sessions"

    private var routineActivity: Activity<MariaActivityAttributes>?
    private var sessionActivity: Activity<MariaActivityAttributes>?
    private var shownRoutine: MariaActivityAttributes.ContentState?
    private var shownSession: MariaActivityAttributes.ContentState?

    private init() {}

    static var isAllowed: Bool {
        WidgetSnapshotWriter.isAllowed && ActivityAuthorizationInfo().areActivitiesEnabled
    }

    static var sessionsEnabled: Bool {
        UserDefaults.standard.object(forKey: sessionsKey) as? Bool ?? true
    }

    // MARK: Routine

    /// Starts the routine's activity or moves it to this step. `elapsed`: seconds the step has run (nil while it
    /// waits for its start); `target`: a timer's or challenge's length (counts down).
    func updateRoutine(_ routine: Routine, step: RoutineStep, stepIndex: Int, stepCount: Int,
                       elapsed: TimeInterval?, target: TimeInterval?, paused: Bool) {
        guard Self.isAllowed else { return }
        var state = MariaActivityAttributes.ContentState.routineStep(title: step.displayTitle, symbol: step.symbol,
                                                                     index: stepIndex, count: stepCount,
                                                                     elapsed: elapsed, target: target, paused: paused)
        // A prayer step's name stays private on the Lock Screen (redacted while the device is locked).
        if step.kind == .prayer { state.isPrivate = true }
        if let activity = routineActivity, activity.attributes.routineID == routine.id {
            // Swiped away on the Lock Screen: it stays away for this run.
            guard Self.isLive(activity), shownRoutine.map({ !$0.isClose(to: state) }) ?? true else { return }
            shownRoutine = state
            let content = ActivityContent(state: state, staleDate: Self.staleDate(for: state), relevanceScore: 80)
            Task { await activity.update(content) }
            return
        }
        endAll(except: nil)
        let attributes = MariaActivityAttributes(kind: Self.kind(of: routine), title: routine.displayTitle, routineID: routine.id,
                                                 symbol: Self.symbol(of: routine), palette: Palette.dawn.rawValue)
        routineActivity = request(attributes, state: state, relevance: 80)
        shownRoutine = routineActivity == nil ? nil : state
    }

    /// The routine ended: a completed one shows its seal for a few minutes, an ended one leaves at once.
    func finishRoutine(completed: Bool) {
        guard let activity = routineActivity else { return }
        routineActivity = nil
        let last = shownRoutine
        shownRoutine = nil
        Self.end(activity, finishedFrom: completed ? last : nil, keepFor: 5 * 60)
    }

    /// Closing the routine screen: whatever is still running ends now (a finished one keeps its few minutes).
    func endRoutine() {
        guard let activity = routineActivity else { return }
        routineActivity = nil
        shownRoutine = nil
        Self.end(activity, finishedFrom: nil, keepFor: 0)
    }

    // MARK: Session (practice)

    /// Starts the practice's activity or brings it up to date (a new segment, pause, resume, a jump).
    func updateSession(_ spec: PracticeSpec, segmentIndex: Int, segmentTitle: String, elapsed: TimeInterval,
                       duration: TimeInterval, paused: Bool) {
        guard Self.isAllowed, Self.sessionsEnabled else { return }
        let state = MariaActivityAttributes.ContentState.session(segmentTitle: segmentTitle, index: segmentIndex,
                                                                 count: spec.segments.count, elapsed: elapsed,
                                                                 duration: duration, paused: paused)
        if let activity = sessionActivity, activity.attributes.routineID == spec.id {
            guard Self.isLive(activity), shownSession.map({ !$0.isClose(to: state) }) ?? true else { return }
            shownSession = state
            let content = ActivityContent(state: state, staleDate: Self.staleDate(for: state), relevanceScore: 60)
            Task { await activity.update(content) }
            return
        }
        endAll(except: nil)
        // A prayer's title stays private on the Lock Screen ("Quiet moment" while the device is locked).
        let attributes = MariaActivityAttributes(kind: "practice", title: spec.title, routineID: spec.id,
                                                 symbol: spec.symbol, palette: spec.palette.rawValue,
                                                 isPrivate: spec.kind == .prayer ? true : nil)
        sessionActivity = request(attributes, state: state, relevance: 60)
        shownSession = sessionActivity == nil ? nil : state
    }

    /// The practice ended: completed, it says "Done." for two minutes; otherwise it leaves at once.
    func finishSession(completed: Bool) {
        guard let activity = sessionActivity else { return }
        sessionActivity = nil
        let last = shownSession
        shownSession = nil
        Self.end(activity, finishedFrom: completed ? last : nil, keepFor: 2 * 60)
    }

    /// Closing the player: whatever is still running ends now.
    func endSession() {
        guard let activity = sessionActivity else { return }
        sessionActivity = nil
        shownSession = nil
        Self.end(activity, finishedFrom: nil, keepFor: 0)
    }

    // MARK: Launch

    /// At launch nothing runs yet: activities left by a run that was cut off (the app was closed) end.
    func endOrphans() {
        guard WidgetSnapshotWriter.isAllowed else { return }
        endAll(except: nil)
    }

    // MARK: Helpers

    private func request(_ attributes: MariaActivityAttributes, state: MariaActivityAttributes.ContentState,
                         relevance: Double) -> Activity<MariaActivityAttributes>? {
        do {
            let content = ActivityContent(state: state, staleDate: Self.staleDate(for: state), relevanceScore: relevance)
            return try Activity.request(attributes: attributes, content: content, pushType: nil)
        } catch {
            print("[Maria] Live Activity: \(error)")
            return nil
        }
    }

    /// Ends every Maria activity but the one kept (and forgets the ones it ended).
    private func endAll(except kept: Activity<MariaActivityAttributes>?) {
        for activity in Activity<MariaActivityAttributes>.activities where activity.id != kept?.id {
            if activity.id == routineActivity?.id {
                routineActivity = nil
                shownRoutine = nil
            }
            if activity.id == sessionActivity?.id {
                sessionActivity = nil
                shownSession = nil
            }
            Self.end(activity, finishedFrom: nil, keepFor: 0)
        }
    }

    /// `finishedFrom`: the last state, shown finished for `keepFor` seconds; nil ends it right away.
    private static func end(_ activity: Activity<MariaActivityAttributes>, finishedFrom last: MariaActivityAttributes.ContentState?,
                            keepFor seconds: TimeInterval) {
        if var closing = last, seconds > 0 {
            closing.finished = true
            closing.pausedAt = nil
            let until = Date().addingTimeInterval(seconds)
            let content = ActivityContent(state: closing, staleDate: until, relevanceScore: 10)
            Task { await activity.end(content, dismissalPolicy: .after(until)) }
        } else {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Still on screen and ours to update (not ended, not swiped away).
    private static func isLive(_ activity: Activity<MariaActivityAttributes>) -> Bool {
        activity.activityState == .active || activity.activityState == .stale
    }

    /// Past its countdown (plus a margin) – or an hour on – the activity counts as stale (the time hides).
    private static func staleDate(for state: MariaActivityAttributes.ContentState) -> Date {
        (state.endsAt ?? Date().addingTimeInterval(3600)).addingTimeInterval(15 * 60)
    }

    private static func kind(of routine: Routine) -> String {
        if routine.isPrayer { return "prayer" }
        if routine.isIncantation { return "incantation" }
        return "routine"
    }

    private static func symbol(of routine: Routine) -> String {
        if routine.isPrayer { return routine.prayerStep?.symbol ?? "hands.sparkles" }
        if routine.isIncantation { return routine.audioStep?.symbol ?? "megaphone.fill" }
        return "sunrise.fill"
    }
}

extension MariaActivityAttributes.ContentState {
    /// A routine's step: waiting, running (counting up, or down to its target) or paused.
    static func routineStep(title: String, symbol: String, index: Int, count: Int, elapsed: TimeInterval?,
                            target: TimeInterval?, paused: Bool, now: Date = Date()) -> Self {
        var state = Self(stepTitle: title, stepSymbol: symbol, stepIndex: index, stepCount: count)
        guard let elapsed else { return state }
        let start = now.addingTimeInterval(-max(0, elapsed)).rounded
        state.startedAt = start
        if let target, target > 0 { state.endsAt = start.addingTimeInterval(target) }
        if paused { state.pausedAt = now.rounded }
        return state
    }

    /// A practice's segment, counting down to the practice's end.
    static func session(segmentTitle: String, index: Int, count: Int, elapsed: TimeInterval, duration: TimeInterval,
                        paused: Bool, now: Date = Date()) -> Self {
        var state = Self(stepTitle: segmentTitle, stepSymbol: "", stepIndex: index, stepCount: max(1, count))
        let start = now.addingTimeInterval(-max(0, elapsed)).rounded
        state.startedAt = start
        if duration > 0 { state.endsAt = start.addingTimeInterval(duration) }
        if paused { state.pausedAt = now.rounded }
        return state
    }

    /// The same as shown – apart from clock drift of a second or two (the player reports every few seconds).
    func isClose(to other: Self) -> Bool {
        func near(_ a: Date?, _ b: Date?) -> Bool {
            switch (a, b) {
            case (nil, nil): return true
            case let (a?, b?): return abs(a.timeIntervalSince(b)) < 1.5
            default: return false
            }
        }
        guard stepTitle == other.stepTitle, stepSymbol == other.stepSymbol, stepIndex == other.stepIndex,
              stepCount == other.stepCount, finished == other.finished else { return false }
        let isPaused = pausedAt != nil
        let wasPaused = other.pausedAt != nil
        guard isPaused == wasPaused else { return false }
        return near(startedAt, other.startedAt) && near(endsAt, other.endsAt)
    }
}

private extension Date {
    /// Whole seconds – the shown time doesn't jump by fractions between updates.
    var rounded: Date {
        Date(timeIntervalSinceReferenceDate: timeIntervalSinceReferenceDate.rounded())
    }
}
#endif
