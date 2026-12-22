import XCTest
@testable import MariaCore

/// Time left out loud (cold shower, plank) and changing the order of a run.
final class RoutineCountdownTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    // MARK: Time left

    func testColdShowerSaysTheTimeLeft() {
        let cues = RoutineCountdown.cues(target: 120, every: 30, kind: .timer, autoFinish: true)
        let spoken = cues.filter { $0.text != nil }.map { "\(Int($0.at)) \($0.text!)" }
        XCTAssertEqual(spoken, ["30 1 minute 30 left", "60 1 minute left", "90 30 seconds left", "110 10 seconds left",
                                "115 Five", "116 Four", "117 Three", "118 Two", "119 One", "120 Done!"])
        XCTAssertEqual(cues.filter { $0.signal == .tick }.map(\.at), [10, 20, 40, 50, 70, 80, 100], "a soft tick every 10 seconds")
        XCTAssertEqual(cues.filter { $0.signal == .count }.map(\.remaining), [5, 4, 3, 2, 1])
        XCTAssertEqual(cues.last?.signal, .finish)
        XCTAssertTrue(cues.last?.finishes ?? false, "ends itself – hands are wet")
        XCTAssertEqual(cues.filter(\.finishes).count, 1)
        XCTAssertEqual(cues.first { $0.at == 90 }?.remaining, 30)

        AppLanguage.chosen = .de
        let german = RoutineCountdown.cues(target: 120, every: 30, kind: .timer, autoFinish: true).compactMap(\.text)
        XCTAssertEqual(german, ["Noch 1 Minute 30", "Noch 1 Minute", "Noch 30 Sekunden", "Noch 10 Sekunden",
                                "Fünf", "Vier", "Drei", "Zwei", "Eins", "Geschafft!"])
    }

    func testCuesAreOrderedOncePerSecond() {
        for target in [1, 3, 8, 12, 20, 45, 60, 95, 120, 300, 3600] {
            for every in [0, 10, 15, 30, 60] {
                for kind in [RoutineStepKind.timer, .challenge] {
                    let cues = RoutineCountdown.cues(target: target, every: every, kind: kind, autoFinish: false, limit: target + 120)
                    let times = cues.map(\.at)
                    XCTAssertEqual(times, times.sorted(), "\(target) \(every) \(kind)")
                    XCTAssertEqual(Set(times).count, times.count, "one cue per second – \(target) \(every) \(kind)")
                    XCTAssertTrue(cues.contains { $0.signal == .finish && $0.at == TimeInterval(target) })
                    XCTAssertTrue(cues.allSatisfy { $0.at > 0 }, "nothing at the very start")
                }
            }
        }
    }

    func testWithoutSpokenTimeTicksAndCountsStay() {
        let cues = RoutineCountdown.cues(target: 120, every: 0, kind: .timer, autoFinish: true)
        XCTAssertEqual(cues.compactMap(\.text), ["Done!"], "the time is not spoken – only the end")
        XCTAssertEqual(cues.filter { $0.signal == .tick }.count, 11)
        XCTAssertEqual(cues.filter { $0.signal == .count }.count, 5, "the last seconds still count – as sounds")
        XCTAssertTrue(cues.filter { $0.signal == .count }.allSatisfy { $0.text == nil })
    }

    func testShortStepsCountOnly() {
        let short = RoutineCountdown.cues(target: 8, every: 30, kind: .timer, autoFinish: true)
        XCTAssertEqual(short.map(\.signal), [.count, .count, .count, .count, .count, .finish])
        XCTAssertEqual(short.first?.at, 3)
        let tiny = RoutineCountdown.cues(target: 3, every: 30, kind: .timer, autoFinish: true)
        XCTAssertEqual(tiny.map(\.remaining), [2, 1, 0])
        XCTAssertEqual(RoutineCountdown.cues(target: 1, every: 30, kind: .timer, autoFinish: true).count, 1)
        XCTAssertEqual(RoutineCountdown.announcementMarks(target: 45, every: 30), [30, 10])
        XCTAssertEqual(RoutineCountdown.announcementMarks(target: 12, every: 30), [])
        XCTAssertEqual(RoutineCountdown.announcementMarks(target: 120, every: 0), [])
        XCTAssertEqual(RoutineCountdown.announcementMarks(target: 300, every: 60), [240, 180, 120, 60, 30, 10])
    }

    func testPlankCountsDownThenBurns() {
        let cues = RoutineCountdown.cues(target: 300, every: 30, kind: .challenge, autoFinish: false, limit: 390)
        let text = Dictionary(uniqueKeysWithValues: cues.compactMap { cue in cue.text.map { (Int(cue.at), $0) } })
        XCTAssertEqual(text[30], "4 minutes 30 left")
        XCTAssertEqual(text[270], "30 seconds left")
        XCTAssertEqual(text[290], "10 seconds left")
        XCTAssertEqual(text[299], "One")
        XCTAssertEqual(text[300], "Goal reached! Keep going if you can.")
        XCTAssertEqual(text[330], "5 minutes 30 – strong!")
        XCTAssertFalse(cues.contains { $0.finishes }, "a challenge never stops by itself")
        XCTAssertTrue(cues.filter { $0.at > 300 }.allSatisfy { $0.signal == .fire && $0.remaining < 0 })
    }

    func testOpenTimerKeepsCounting() {
        let cues = RoutineCountdown.cues(target: 60, every: 30, kind: .timer, autoFinish: false, limit: 120)
        XCTAssertFalse(cues.contains { $0.finishes })
        XCTAssertEqual(cues.filter { $0.signal == .beyond }.compactMap(\.text), ["1 minute 30", "2 minutes"])
    }

    func testPhrasesForTheVoice() throws {
        let cold = try XCTUnwrap(Routine.morning.steps.first { $0.id == "cold-shower" })
        let phrases = RoutineCountdown.phrases(for: cold)
        XCTAssertEqual(phrases.count, Set(phrases).count)
        for line in ["1 minute 30 left", "1 minute left", "30 seconds left", "10 seconds left", "Five", "One", "Done!"] {
            XCTAssertTrue(phrases.contains(line), line)
        }
        XCTAssertTrue(RoutineCountdown.phrases(for: Routine.newStep(.check)).isEmpty)

        let items = RoutinePhrases.items(for: .morning).map(\.text)
        XCTAssertEqual(items.count, Set(items).count, "each line once")
        for line in ["10 seconds left", "Five", "Four", "4 minutes 30 left", "Halfway"] {
            XCTAssertTrue(items.contains(line), line)
        }
    }

    // MARK: Order

    func testNextPendingStep() {
        XCTAssertEqual(RoutineFlow.nextPending(after: 1, finished: [true, false, false]), 2)
        XCTAssertEqual(RoutineFlow.nextPending(after: 0, finished: [false, true, false]), 2, "done steps are passed")
        XCTAssertEqual(RoutineFlow.nextPending(after: 1, finished: [false, false, true]), 0, "an earlier open step")
        XCTAssertNil(RoutineFlow.nextPending(after: 2, finished: [true, true, true]))
        XCTAssertNil(RoutineFlow.nextPending(after: 0, finished: [false]), "the only step is the current one")
        XCTAssertEqual(RoutineFlow.upcoming(current: 1, finished: [true, false, false, true, false]), [2, 4])
    }

    func testMovingTheStepsAhead() {
        let items = ["a", "b", "c", "d", "e"]
        let finished = [true, false, false, true, false]
        XCTAssertEqual(RoutineFlow.movingUpcoming(items, current: 1, finished: finished, from: IndexSet(integer: 1), to: 0),
                       ["a", "b", "e", "d", "c"], "done steps keep their places")
        let open = [false, false, false, false]
        XCTAssertEqual(RoutineFlow.movingUpcoming(["a", "b", "c", "d"], current: 0, finished: open, from: IndexSet(integer: 0), to: 3),
                       ["a", "c", "d", "b"])
        XCTAssertEqual(RoutineFlow.movingUpcoming(["a", "b", "c", "d"], current: 0, finished: open, from: IndexSet(integer: 2), to: 0),
                       ["a", "d", "b", "c"])
        XCTAssertEqual(RoutineFlow.movingUpcoming(["a", "b", "c", "d"], current: 0, finished: open, from: IndexSet([0, 1]), to: 3),
                       ["a", "d", "b", "c"])
        XCTAssertEqual(RoutineFlow.movingUpcoming(["a", "b"], current: 0, finished: [false, false], from: IndexSet(integer: 5), to: 0),
                       ["a", "b"], "nothing to move")
    }

    func testSavingTheOrderKeepsTheOtherSteps() {
        let morning = Routine.morning
        let run = ["water", "teeth", "cold-shower", "breathing", "plank"]
        XCTAssertEqual(morning.applyingOrder(run).steps.map(\.id),
                       ["water", "teeth", "cold-shower", "breathing", "plank", "prayer", "incantations"])
        XCTAssertEqual(morning.applyingOrder(["x", "plank", "water", "plank"]).steps.map(\.id),
                       ["plank", "cold-shower", "teeth", "water", "breathing", "prayer", "incantations"],
                       "unknown and repeated ids are ignored, the rest keeps its place")
        XCTAssertEqual(morning.applyingOrder(morning.steps.map(\.id)), morning)
        XCTAssertEqual(morning.applyingOrder([]), morning)
    }
}
