import XCTest
@testable import MariaCore

final class CheckInTests: XCTestCase {
    private let catalog: [String: TimeInterval] = {
        var map: [String: TimeInterval] = [:]
        for practice in MariaCSV.parse(SeedLibrary.csv).bundle.practices { map[practice.id] = practice.duration }
        return map
    }()

    private func recommend(_ answers: CheckInAnswers, _ moment: DayMoment = .afternoon) -> CheckInResult {
        CheckIn.recommend(answers, catalog: catalog, moment: moment)
    }

    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testEveryCandidateExistsInTheSeed() {
        for candidate in CheckIn.candidates {
            XCTAssertNotNil(catalog[candidate.id], "check-in candidate \(candidate.id) is missing from the seed library")
        }
        XCTAssertEqual(Set(CheckIn.candidates.map(\.id)).count, CheckIn.candidates.count, "duplicate candidates")
    }

    func testCravingGetsUrgeSurfing() {
        let r = recommend(CheckInAnswers(energy: 4, pleasantness: 2, body: [.craving], need: .calm, minutes: 10))
        XCTAssertEqual(r.primary?.practiceID, "urge-surfing")
        XCTAssertEqual(r.alternatives.count, 2)
    }

    func testWoundUpGetsBreathWork() {
        let r = recommend(CheckInAnswers(energy: 5, pleasantness: 1, mind: [.racing], body: [.shallowBreath, .tense], need: .calm, minutes: 5))
        XCTAssertEqual(r.quadrant, .stressed)
        XCTAssertTrue(["cyclic-sighing", "physiological-sigh", "coherent-breathing"].contains(r.primary?.practiceID ?? ""), "\(String(describing: r.primary))")
        XCTAssertLessThanOrEqual(r.primary?.minutes ?? 99, 8)
    }

    func testSleepAtNight() {
        let r = recommend(CheckInAnswers(energy: 2, pleasantness: 3, mind: [.racing], need: .sleep, minutes: 20), .night)
        XCTAssertTrue(["body-scan-sleep", "yoga-nidra", "relax-478"].contains(r.primary?.practiceID ?? ""), "\(String(describing: r.primary))")
        let all = [r.primary!] + r.alternatives
        XCTAssertFalse(all.contains { $0.practiceID == "kapalabhati" })
    }

    func testFocusWithLittleTime() {
        let r = recommend(CheckInAnswers(energy: 3, pleasantness: 3, mind: [.scattered], need: .focus, minutes: 2), .morning)
        XCTAssertEqual(r.primary?.practiceID, "focus-primer")
    }

    func testBeforeABigMoment() {
        let r = recommend(CheckInAnswers(energy: 4, pleasantness: 3, mind: [.worried], need: .perform, minutes: 10))
        XCTAssertEqual(r.primary?.practiceID, "performance-rehearsal")
    }

    func testInnerCritic() {
        let r = recommend(CheckInAnswers(energy: 2, pleasantness: 2, mind: [.selfCritical], need: .kindness, minutes: 5))
        XCTAssertEqual(r.primary?.practiceID, "self-compassion-break")
    }

    func testDrainedAtMiddayNeedsRest() {
        let r = recommend(CheckInAnswers(energy: 1, pleasantness: 2, mind: [.foggy], body: [.tired], need: .rest, minutes: 10), .midday)
        XCTAssertEqual(r.primary?.practiceID, "nsdr-10")
        XCTAssertEqual(r.quadrant, .drained)
    }

    func testNeverMuchLongerThanTheTimeAvailable() {
        for minutes in CheckInAnswers.timeChoices {
            for need in CheckInNeed.allCases {
                for energy in 1...5 {
                    for pleasantness in [1, 3, 5] {
                        let r = recommend(CheckInAnswers(energy: energy, pleasantness: pleasantness, need: need, minutes: minutes))
                        let picks = [r.primary].compactMap { $0 } + r.alternatives
                        XCTAssertEqual(picks.count, 3)
                        XCTAssertEqual(Set(picks.map(\.practiceID)).count, 3, "duplicate picks")
                        for pick in picks {
                            XCTAssertLessThanOrEqual(Double(pick.minutes), Double(minutes) * 1.3 + 1.5, "\(pick.practiceID) for \(minutes) min, need \(need)")
                            XCTAssertFalse(pick.reason.isEmpty)
                        }
                    }
                }
            }
        }
    }

    func testSummaryAndQuadrants() {
        XCTAssertEqual(CheckIn.quadrant(for: CheckInAnswers(energy: 5, pleasantness: 5)), .energized)
        XCTAssertEqual(CheckIn.quadrant(for: CheckInAnswers(energy: 1, pleasantness: 5)), .calm)
        XCTAssertEqual(CheckIn.quadrant(for: CheckInAnswers(energy: 1, pleasantness: 1)), .drained)
        XCTAssertEqual(CheckIn.quadrant(for: CheckInAnswers(energy: 3, pleasantness: 3)), .steady)
        let r = recommend(CheckInAnswers(energy: 5, pleasantness: 2, mind: [.racing, .worried], body: [.tense], need: .calm, minutes: 10))
        XCTAssertEqual(r.summary, "Wound up · racing & worried mind · tense body")
    }

    // MARK: Faith content only when chosen

    func testNoMomentSuggestsPrayerByItself() {
        for moment in DayMoment.allCases {
            XCTAssertFalse(moment.suggestedKinds.contains(.prayer), "\(moment) suggests prayer unasked")
        }
    }

    func testFaithContentIsRecognised() {
        let specs = MariaCSV.parse(SeedLibrary.csv).bundle.practices
        let spiritual = Set(specs.filter(\.isSpiritual).map(\.id))
        for id in ["serenity-prayer", "centering-prayer", "dhikr", "evening-gratitude",
                   "anapanasati", "vipassana-noting", "zazen", "kinhin", "tonglen", "so-hum", "kirtan-kriya"] {
            XCTAssertTrue(spiritual.contains(id), "\(id) is faith content")
        }
        for id in ["yoga-nidra", "trataka", "kapalabhati", "zhan-zhuang", "progressive-relaxation", "autogenic-training",
                   "loving-kindness", "cyclic-sighing", "box-breathing"] {
            XCTAssertFalse(spiritual.contains(id), "\(id) is a body, breath or focus technique")
        }
        XCTAssertTrue(SpiritualContent.isSpiritual(kind: .meditation, tags: [" Zen "]))
        XCTAssertTrue(SpiritualContent.isSpiritual(kind: .prayer, tags: []))
        XCTAssertFalse(SpiritualContent.isSpiritual(kind: .meditation, tags: ["yoga", "breath"]))
    }

    /// The app leaves faith content out of the catalog until it was chosen – the check-in still finds three picks.
    func testCheckInWorksWithoutFaithContent() {
        let specs = MariaCSV.parse(SeedLibrary.csv).bundle.practices
        var secular: [String: TimeInterval] = [:]
        for spec in specs where !spec.isSpiritual { secular[spec.id] = spec.duration }
        for need in CheckInNeed.allCases {
            for moment in DayMoment.allCases {
                let r = CheckIn.recommend(CheckInAnswers(energy: 3, pleasantness: 3, need: need, minutes: 10), catalog: secular, moment: moment)
                let picks = [r.primary].compactMap { $0 } + r.alternatives
                XCTAssertEqual(picks.count, 3, "\(need) at \(moment)")
                XCTAssertTrue(picks.allSatisfy { secular[$0.practiceID] != nil })
            }
        }
    }

    func testRecordRoundTrips() throws {
        let answers = CheckInAnswers(energy: 4, pleasantness: 2, mind: [.racing], body: [.tense], need: .calm, minutes: 5)
        let record = CheckInRecord(date: Date(timeIntervalSince1970: 1_800_000_000), answers: answers, result: recommend(answers))
        let data = try JSONEncoder().encode(record)
        XCTAssertEqual(try JSONDecoder().decode(CheckInRecord.self, from: data), record)
    }
}
