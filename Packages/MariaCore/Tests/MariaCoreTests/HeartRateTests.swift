import XCTest
@testable import MariaCore

final class HeartRateTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    /// A calming session: 80 bpm at the start, 66 at the end of five minutes, one reading every 5 s.
    private var calming: [HeartRateSample] {
        stride(from: -3.0, through: 300, by: 5).map { t in
            HeartRateSample(t: t, bpm: 80 - 14 * max(0, t) / 300)
        }
    }

    func testSummaryStartEndAverage() throws {
        let summary = try XCTUnwrap(HeartRateSummary.make(calming, duration: 300))
        XCTAssertEqual(summary.start, 80, "median of the first 20 s")
        XCTAssertEqual(summary.end, 66, "median of the last 20 s")
        XCTAssertEqual(summary.change, -14)
        XCTAssertEqual(summary.average, 73)
        XCTAssertEqual(summary.low, 66)
        XCTAssertEqual(summary.high, 80)
        XCTAssertLessThanOrEqual(summary.samples.count, HeartRateSummary.chartPoints)
        XCTAssertEqual(summary.samples.first?.bpm ?? 0, 80, accuracy: 1)
    }

    func testTooFewOrImplausibleReadingsGiveNoSummary() {
        XCTAssertNil(HeartRateSummary.make([], duration: 60))
        XCTAssertNil(HeartRateSummary.make([HeartRateSample(t: 3, bpm: 70)], duration: 60))
        XCTAssertNil(HeartRateSummary.make([HeartRateSample(t: 3, bpm: 0), HeartRateSample(t: 8, bpm: 400)], duration: 60))
    }

    func testDownsampleKeepsTheShape() {
        let many = (0..<600).map { HeartRateSample(t: Double($0), bpm: 90 - Double($0) / 20) }
        let few = HeartRateSummary.downsample(many, to: 60)
        XCTAssertEqual(few.count, 60)
        XCTAssertGreaterThan(few.first?.bpm ?? 0, few.last?.bpm ?? 0)
        XCTAssertEqual(HeartRateSummary.downsample(Array(many.prefix(10)), to: 60).count, 10)
    }

    func testAdviceFollowsPulseAndMood() throws {
        let calm = try XCTUnwrap(HeartRateSummary.make(calming, duration: 300))
        XCTAssertTrue(SessionCoach.advice(heartRate: calm, moodAfter: 4).headline.contains("14"))

        let rising = [HeartRateSample(t: 0, bpm: 62), HeartRateSample(t: 120, bpm: 70), HeartRateSample(t: 240, bpm: 74)]
        let up = try XCTUnwrap(HeartRateSummary.make(rising, duration: 240))
        XCTAssertEqual(SessionCoach.advice(heartRate: up, moodAfter: 3).practiceID, "relax-478")
        XCTAssertNil(SessionCoach.advice(heartRate: up, moodAfter: 3, activating: true).practiceID, "a higher pulse is expected then")

        // A heavy mood comes first, whatever the pulse did.
        XCTAssertEqual(SessionCoach.advice(heartRate: calm, moodAfter: Mood.heavy.rawValue).practiceID, "physiological-sigh")
        XCTAssertFalse(SessionCoach.advice(heartRate: nil, moodAfter: 0).detail.isEmpty)
    }

    func testAdvicePracticesExistInTheSeed() {
        let ids = Set(MariaCSV.parse(SeedLibrary.csv).bundle.practices.map(\.id))
        for id in ["physiological-sigh", "coherent-breathing", "relax-478"] {
            XCTAssertTrue(ids.contains(id), id)
        }
    }

    func testAdviceSpeaksGerman() throws {
        AppLanguage.chosen = .de
        let calm = try XCTUnwrap(HeartRateSummary.make(calming, duration: 300))
        XCTAssertEqual(SessionCoach.advice(heartRate: calm, moodAfter: 4).headline, "Dein Puls ist um 14 gesunken")
    }
}
