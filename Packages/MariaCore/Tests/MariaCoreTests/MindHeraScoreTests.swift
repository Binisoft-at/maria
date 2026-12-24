import XCTest
@testable import MariaCore

/// Maria → Hera score file (<group>/Maria/hera/score.json), format agreed with Hera.
final class MindHeraScoreTests: XCTestCase {
    private let vienna = TimeZone(identifier: "Europe/Vienna") ?? TimeZone(secondsFromGMT: 3600)!

    private func component(_ id: String, _ weight: Double, _ value: Int?) -> MindComponent {
        MindComponent(id: id, title: id, detail: "", weight: weight, value: value)
    }

    private func report(_ day: String, mind: Int?, soul: Int?, mindCoverage: Double = 0.7) -> MindScoreReport {
        let mindParts = [component("mood", 0.25, 80), component("calm", 0.15, 60), component("practice", 0.15, 40),
                         component("lift", 0.05, nil), component("rhythm", 0.10, nil), component("goals", 0.10, nil),
                         component("weekly", 0.20, nil)]
        let soulParts = [component("meaning", 0.25, 70), component("connection", 0.20, 50), component("gratitude", 0.20, 90),
                         component("values", 0.15, 60), component("stillness", 0.20, nil)]
        return MindScoreReport(day: day,
                               mind: MindScore(side: .mind, value: mind, coverage: mindCoverage, components: mindParts),
                               soul: MindScore(side: .soul, value: soul, coverage: 0.8, components: soulParts))
    }

    func testNoValuesMeansNoFile() {
        let data = HeraScoreFile.encode(reports: [report("2026-12-24", mind: nil, soul: nil)], appVersion: "1.0",
                                        writtenAt: Date(timeIntervalSince1970: 0), timeZone: vienna)
        XCTAssertNil(data)
    }

    func testDocumentShape() throws {
        let written = Date(timeIntervalSince1970: 1_798_095_600) // 2026-12-24 07:00 UTC
        let data = try XCTUnwrap(HeraScoreFile.encode(reports: [report("2026-12-23", mind: 60, soul: nil),
                                                                report("2026-12-24", mind: 64, soul: 68)],
                                                      appVersion: "1.2", writtenAt: written, timeZone: vienna))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["v"] as? Int, 1)
        XCTAssertEqual(json["source"] as? String, "maria")
        XCTAssertEqual(json["appVersion"] as? String, "1.2")
        XCTAssertEqual(json["writtenAt"] as? String, "2026-12-24T08:00:00+01:00")
        XCTAssertEqual(json["scoreVersion"] as? Int, MindScoreReport.version)
        let scores = try XCTUnwrap(json["scores"] as? [[String: Any]])
        XCTAssertEqual(scores.map { "\($0["kind"]!)@\($0["day"]!)" }, ["mind@2026-12-23", "mind@2026-12-24", "soul@2026-12-24"])
        XCTAssertNil(scores[0]["tip"], "Only the newest day of a kind carries a tip")
        XCTAssertNotNil(scores[1]["tip"])
        XCTAssertNotNil(scores[2]["tip"])
        XCTAssertEqual(scores[1]["value"] as? Int, 64)
        XCTAssertEqual(scores[1]["confidence"] as? String, "medium")
        XCTAssertEqual(scores[2]["confidence"] as? String, "high")
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(".000"), "No fractional seconds")
    }

    func testPartsOnlyWithDataAndWeightsAddUpTo100() throws {
        let entries = HeraScoreFile.entries(from: [report("2026-12-24", mind: 64, soul: 68)])
        let mind = try XCTUnwrap(entries.first { $0.kind == "mind" })
        XCTAssertEqual(mind.parts?.map(\.id), ["mood", "calm", "practice"])
        XCTAssertEqual(mind.parts?.reduce(0) { $0 + $1.weight }, 100)
        XCTAssertEqual(mind.parts?.map(\.weight), [46, 27, 27], "25/15/15 of 55 % → largest remainder")
        let soul = try XCTUnwrap(entries.first { $0.kind == "soul" })
        XCTAssertEqual(soul.parts?.reduce(0) { $0 + $1.weight }, 100)
        for part in (mind.parts ?? []) + (soul.parts ?? []) {
            XCTAssertLessThanOrEqual(part.en.count, HeraScoreFile.maxNameLength)
            XCTAssertLessThanOrEqual(part.de.count, HeraScoreFile.maxNameLength)
        }
        XCTAssertEqual(soul.parts?.first { $0.id == "meaning" }?.de, "Sinn")
    }

    func testTipPrefersMissingWeeklyCheckThenBiggestGain() throws {
        let entries = HeraScoreFile.entries(from: [report("2026-12-24", mind: 64, soul: 68)])
        XCTAssertEqual(entries.first { $0.kind == "mind" }?.tip?.url, "maria://mind/weekly")
        // Soul has all weekly parts: biggest gain is connection (0.20 × 50) over practice-free parts.
        XCTAssertEqual(entries.first { $0.kind == "soul" }?.tip?.de, HeraScoreFile.tips["connection"]?.de)
    }

    func testDoneWeeklyCheckIsNeverTheTip() throws {
        let parts = [component("mood", 0.25, 90), component("calm", 0.15, 90), component("weekly", 0.20, 20)]
        let score = MindScore(side: .mind, value: 70, coverage: 0.6, components: parts)
        XCTAssertEqual(HeraScoreFile.tip(for: score)?.url, "maria://breathe")
    }

    func testLinksAreWrittenWithoutEscapedSlashes() throws {
        let data = try XCTUnwrap(HeraScoreFile.encode(reports: [report("2026-12-24", mind: 64, soul: 68)], appVersion: "1",
                                                      writtenAt: Date(timeIntervalSince1970: 0), timeZone: vienna))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"maria://"))
        XCTAssertFalse(text.contains("\\/"))
    }

    func testAllTipsAreShortAndOpenMaria() {
        for (id, tip) in HeraScoreFile.tips {
            XCTAssertLessThanOrEqual(tip.en.count, HeraScoreFile.maxTipLength, id)
            XCTAssertLessThanOrEqual(tip.de.count, HeraScoreFile.maxTipLength, id)
            XCTAssertTrue(tip.url.hasPrefix("maria://"), id)
        }
        for (id, name) in HeraScoreFile.partNames {
            XCTAssertLessThanOrEqual(name.en.count, HeraScoreFile.maxNameLength, id)
            XCTAssertLessThanOrEqual(name.de.count, HeraScoreFile.maxNameLength, id)
        }
    }

    func testOneEntryPerKindAndDayLastWinsAndAtMost62Days() {
        var reports = [report("2026-12-24", mind: 10, soul: nil), report("2026-12-24", mind: 20, soul: nil)]
        XCTAssertEqual(HeraScoreFile.entries(from: reports).map(\.value), [20])
        reports = (0..<80).compactMap { offset in
            MindDays.day("2026-12-24", adding: -offset).map { report($0, mind: 50, soul: 50) }
        }
        let entries = HeraScoreFile.entries(from: reports)
        XCTAssertEqual(Set(entries.map(\.day)).count, HeraScoreFile.maxDays)
        XCTAssertEqual(entries.last?.day, "2026-12-24")
        XCTAssertEqual(entries.count, HeraScoreFile.maxDays * 2)
    }

    func testMalformedDaysAndClampedValues() {
        let entries = HeraScoreFile.entries(from: [report("24.12.2026", mind: 50, soul: 50), report("2026-12-24", mind: 140, soul: -5)])
        XCTAssertEqual(entries.map(\.day), ["2026-12-24", "2026-12-24"])
        XCTAssertEqual(entries.map(\.value), [100, 0])
    }

    func testStaysUnder128KB() throws {
        let reports = (0..<62).compactMap { offset in
            MindDays.day("2026-12-24", adding: -offset).map { report($0, mind: 55, soul: 66) }
        }
        let data = try XCTUnwrap(HeraScoreFile.encode(reports: reports, appVersion: "1", writtenAt: Date(), timeZone: vienna))
        XCTAssertLessThanOrEqual(data.count, HeraScoreFile.maxBytes)
    }

    func testDeterministic() {
        let reports = [report("2026-12-23", mind: 60, soul: 61), report("2026-12-24", mind: 64, soul: 68)]
        let date = Date(timeIntervalSince1970: 1_798_095_600)
        XCTAssertEqual(HeraScoreFile.encode(reports: reports, appVersion: "1", writtenAt: date, timeZone: vienna),
                       HeraScoreFile.encode(reports: reports.reversed(), appVersion: "1", writtenAt: date, timeZone: vienna))
    }

    /// Fixtures/hera/score.json is the sample Hera's tests read byte for byte: made-up inputs through the real engine.
    func testSampleFixtureMatchesEngineAndEncoder() throws {
        var days: [MindDayInput] = []
        for (offset, p) in [(6, 3), (5, 4), (4, 2), (3, 4), (2, 3), (1, 4), (0, 4)] {
            let day = try XCTUnwrap(MindDays.day("2026-12-24", adding: -offset))
            days.append(MindDayInput(day: day,
                                     checkIns: [MindCheckInSignal(energy: 3, pleasantness: p,
                                                                  mindStates: offset == 4 ? ["racing", "worried"] : ["clear"])],
                                     sessionMoodsAfter: [4], moodLifts: [1], mindfulMinutes: offset % 2 == 0 ? 12 : 5,
                                     goalMinutes: 5, routinePlanned: true, routineDone: offset != 4,
                                     journalEntries: offset % 3 == 0 ? 1 : 0, journalMoods: [],
                                     journalMeaning: offset % 3 == 0 ? [4] : [],
                                     gratitudeNotes: offset == 0 ? 1 : 0, heartPractices: offset == 2 ? 1 : 0))
        }
        let weekly = [MindWeeklyCheck(date: Date(timeIntervalSince1970: 1_798_020_000), day: "2026-12-23",
                                      answers: ["calm": 3, "energy": 4, "focus": 3, "goals": 4, "meaning": 4, "connection": 3,
                                                "gratitude": 5, "values": 4])]
        let history = MindScoreEngine.history(endingOn: "2026-12-24", count: 3, days: days, weekly: weekly,
                                              settings: MindScoreSettings(dailyGoalMinutes: 10, hasGoals: true))
        let data = try XCTUnwrap(HeraScoreFile.encode(reports: history, appVersion: "1.0",
                                                      writtenAt: Date(timeIntervalSince1970: 1_798_095_600), timeZone: vienna))
        let base = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let fixture = try Data(contentsOf: base.appendingPathComponent("hera/score.json"))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), String(decoding: fixture, as: UTF8.self))
    }

    func testPaths() {
        let app = URL(fileURLWithPath: "/group/Maria", isDirectory: true)
        XCTAssertEqual(HeraScoreFile.fileURL(appFolder: app).path, "/group/Maria/hera/score.json")
        XCTAssertEqual(HeraScoreFile.heraFolder(appFolder: app).path, "/group/Hera")
    }
}
