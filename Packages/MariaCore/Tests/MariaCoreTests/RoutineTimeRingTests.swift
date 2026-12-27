import XCTest
@testable import MariaCore

/// The watch routine's frame as a clock: should (a goal), expected (your usual time or the estimate), part by part.
final class RoutineTimeRingTests: XCTestCase {
    // MARK: Should – a goal

    func testGoalFillsTheFirstLapThenRunsASecondOne() {
        let half = RoutineTimeRing.at(.goal(120, record: 0), elapsed: 60)
        XCTAssertEqual(half.fraction, 0.5, accuracy: 0.001)
        XCTAssertEqual(half.overtime, 0)
        XCTAssertTrue(half.isGoal)

        let over = RoutineTimeRing.at(.goal(120, record: 0), elapsed: 150)
        XCTAssertEqual(over.fraction, 1)
        XCTAssertEqual(over.overtime, 0.25, accuracy: 0.001)

        // The second lap stays full past twice the goal.
        XCTAssertEqual(RoutineTimeRing.at(.goal(120, record: 0), elapsed: 400).overtime, 1)
    }

    func testRecordIsMarkedUntilYouPassIt() {
        // A record below the goal sits on the first lap.
        let below = RoutineTimeRing.at(.goal(120, record: 90), elapsed: 30)
        XCTAssertEqual(below.mark ?? -1, 0.75, accuracy: 0.001)
        XCTAssertFalse(below.markOnSecondLap)

        // Past the goal it sits on the second lap.
        let above = RoutineTimeRing.at(.goal(120, record: 150), elapsed: 100)
        XCTAssertEqual(above.mark ?? -1, 0.25, accuracy: 0.001)
        XCTAssertTrue(above.markOnSecondLap)

        // Passed: no mark. Far beyond the second lap: no mark either.
        XCTAssertNil(RoutineTimeRing.at(.goal(120, record: 90), elapsed: 91).mark)
        XCTAssertNil(RoutineTimeRing.at(.goal(60, record: 400), elapsed: 10).mark)
    }

    // MARK: Expected

    func testExpectedTimeStaysFullWithoutASecondLap() {
        let ring = RoutineTimeRing.at(.expected(60), elapsed: 45)
        XCTAssertEqual(ring.fraction, 0.75, accuracy: 0.001)
        XCTAssertFalse(ring.isGoal)
        let late = RoutineTimeRing.at(.expected(60), elapsed: 200)
        XCTAssertEqual(late.fraction, 1)
        XCTAssertEqual(late.overtime, 0)
        XCTAssertNil(late.mark)
    }

    func testPartsKeepToThePartOnScreen() {
        let parts: [TimeInterval] = [30, 60, 30]
        // On time: 45 s into 120 s.
        XCTAssertEqual(RoutineTimeRing.at(.parts(parts, current: 1), elapsed: 45).fraction, 45.0 / 120, accuracy: 0.001)
        // Moved on early: the ring jumps to the start of the part on screen.
        XCTAssertEqual(RoutineTimeRing.at(.parts(parts, current: 2), elapsed: 40).fraction, 90.0 / 120, accuracy: 0.001)
        // Slower than expected: it waits at the end of the part on screen.
        XCTAssertEqual(RoutineTimeRing.at(.parts(parts, current: 0), elapsed: 70).fraction, 30.0 / 120, accuracy: 0.001)
        // The last part, late: full.
        XCTAssertEqual(RoutineTimeRing.at(.parts(parts, current: 2), elapsed: 500).fraction, 1)
    }

    func testNothingToMeasureGivesAnEmptyRing() {
        XCTAssertEqual(RoutineTimeRing.at(.goal(0, record: 0), elapsed: 10), .empty)
        XCTAssertEqual(RoutineTimeRing.at(.expected(.nan), elapsed: 10), .empty)
        XCTAssertEqual(RoutineTimeRing.at(.parts([], current: 0), elapsed: 10), .empty)
        XCTAssertEqual(RoutineTimeRing.at(.expected(60), elapsed: -5).fraction, 0)
    }

    // MARK: Your usual time

    func testUsualSecondsIsTheMedianOfYourLastFinishedRuns() {
        func run(_ day: Int, water: TimeInterval, status: RoutineStepResult.Status = .done) -> RoutineRun {
            RoutineRun(routineID: "morning", startedAt: Date(timeIntervalSince1970: Double(day) * 86_400), seconds: water,
                       steps: [RoutineStepResult(stepID: "water", kind: .check, effect: .water, title: "Water", start: 0,
                                                 seconds: water, status: status)])
        }
        // Old runs drop out; skipped steps and taps under 5 s don't count.
        let runs = [run(1, water: 300), run(2, water: 40), run(3, water: 60), run(4, water: 50),
                    run(5, water: 2), run(6, water: 0, status: .skipped)]
        let usual = RoutineTimeRing.usualSeconds(runs, last: 3)
        XCTAssertEqual(usual["water"] ?? 0, 50, accuracy: 0.001)
        XCTAssertNil(RoutineTimeRing.usualSeconds([])["water"])
    }
}
