import XCTest
@testable import MariaCore

/// The countdown before a timer's or challenge's goal – what the watch says, ticks and taps in the last seconds.
final class GoalCountdownTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testColdShowerCountdown() {
        let cues = GoalCountdown.cues(target: 120, every: 30)
        XCTAssertEqual(cues.map(\.at), cues.map(\.at).sorted(), "in order")
        XCTAssertTrue(cues.allSatisfy { $0.at > 0 && $0.at < 120 }, "the goal itself belongs to RoutineCues")
        XCTAssertEqual(cues.filter { $0.left <= 5 }.map(\.left), [5, 4, 3, 2, 1])
        XCTAssertTrue(cues.filter { $0.left <= 5 }.allSatisfy { $0.haptic == .second && $0.text == RoutineCountdown.countWord($0.left) })
        let ten = cues.first { $0.left == 10 }
        XCTAssertEqual(ten?.text, "10 seconds left")
        XCTAssertEqual(ten?.haptic, .lastTen)
        XCTAssertEqual(cues.first { $0.left == 30 }?.text, "30 seconds left")
        XCTAssertEqual(cues.first { $0.left == 20 }?.text, "20 seconds left")
        XCTAssertEqual(cues.first { $0.left == 60 }?.text, "1 minute left")
        XCTAssertEqual(cues.first { $0.left == 90 }?.text, "1 minute 30 left")
        XCTAssertNil(cues.first { $0.left == 50 }?.text, "only the full minutes, 30, 20 and the step's own spacing")
        // A tick and a tap every 10 seconds before the last ten – with the voice off too.
        let marks = cues.filter { $0.left > 10 && $0.left % 10 == 0 }
        XCTAssertEqual(marks.count, 10)
        XCTAssertTrue(marks.allSatisfy { $0.ticks && $0.haptic == .tenMark })
    }

    func testWithoutAnnouncementsTheEndStillCounts() {
        let cues = GoalCountdown.cues(target: 45, every: 0)
        XCTAssertTrue(cues.filter { $0.left > 10 }.allSatisfy { $0.text == nil })
        XCTAssertEqual(cues.compactMap(\.text), ["10 seconds left", "Five", "Four", "Three", "Two", "One"])
        XCTAssertTrue(GoalCountdown.cues(target: 1, every: 30).isEmpty)
    }

    func testCountdownLinesBecomeVoiceClips() {
        let texts = RoutinePhrases.items(for: .morning).map(\.text)
        XCTAssertEqual(texts.count, Set(texts).count, "each line once")
        for line in ["10 seconds left", "Five", "One", "20 seconds left", "1 minute left", "4 minutes 30 left"] {
            XCTAssertTrue(texts.contains(line), line)
        }
        XCTAssertEqual(GoalCountdown.phrases(targets: [60, 120], every: 30).filter { $0 == "10 seconds left" }.count, 1)
    }
}
