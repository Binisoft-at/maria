import XCTest
@testable import MariaCore

/// Binisoft exchange, format v1 (docs/THALIA_EXCHANGE.md) – the tests of the task's §10, numbered alike.
final class ExchangeTests: XCTestCase {
    /// Vienna in November is +01:00 (the fallback only matters where no time zone data is installed).
    private let vienna = TimeZone(identifier: "Europe/Vienna") ?? TimeZone(secondsFromGMT: 3600)!
    private var folder: URL!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("maria-exchange-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Maria", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
        super.tearDown()
    }

    // MARK: - Helpers

    private func date(_ text: String) -> Date {
        guard let date = ExchangeDate.parse(text) else {
            XCTFail("not a date: \(text)")
            return Date(timeIntervalSince1970: 0)
        }
        return date
    }

    private func session(_ uuid: String, _ start: String, minutes: Double, kind: PracticeKind, title: String = "",
                         completed: Bool = true, source: LogSource = .maria, before: Int = 0, after: Int = 0) -> MariaExchangeSession {
        MariaExchangeSession(uuid: uuid, startedAt: date(start), durationSeconds: minutes * 60, kindRaw: kind.rawValue,
                             title: title, completed: completed, sourceRaw: source.rawValue, moodBefore: before, moodAfter: after)
    }

    /// The sample day of Fixtures/exchange/Maria (neutral data).
    private var sampleDay: [MariaExchangeSession] {
        [
            session("0F8E2A10-3C4B-4D5E-8F60-718293A4B5C6", "2026-11-22T07:10:00+01:00", minutes: 10, kind: .meditation, title: "Morgenruhe"),
            session("1A2B3C4D-5E6F-4A7B-8C9D-0E1F2A3B4C5D", "2026-11-22T12:30:00+01:00", minutes: 5, kind: .breakProtocol, title: "Ultra-Rest"),
            session("2B3C4D5E-6F70-4B8C-9DAE-BF0C1D2E3F40", "2026-11-22T22:00:00+01:00", minutes: 60, kind: .sleep, title: "Regen"),
            session("3C4D5E6F-7081-4C9D-AEBF-C0D1E2F30415", "2026-11-22T15:00:00+01:00", minutes: 2, kind: .breathing,
                    title: "Box-Atmung", completed: false),
        ]
    }

    /// The second sample day of Fixtures/exchange/Maria (2026-11-21): a breathing session with a mood before and after,
    /// a late meditation with only a mood after (it ends after midnight) and the day's Mind and Soul numbers.
    private var moodDay: [MariaExchangeSession] {
        [
            session("0F3A0000-0000-4000-8000-000000000001", "2026-11-21T12:45:00+01:00", minutes: 5.5, kind: .breathing,
                    title: "Vier-Sieben-Acht", before: 2, after: 4),
            session("0F3A0000-0000-4000-8000-000000000002", "2026-11-21T23:50:00+01:00", minutes: 30, kind: .meditation,
                    title: "Abendstille", after: 5),
        ]
    }

    private var moodDayScores: [MariaExchangeScore] { [MariaExchangeScore(day: "2026-11-21", mind: 72, soul: 64)] }

    private func fixture(_ path: String) throws -> Data {
        guard let base = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
            throw NSError(domain: "fixtures", code: 1)
        }
        return try Data(contentsOf: base.appendingPathComponent("exchange").appendingPathComponent(path))
    }

    private func dayFile(_ day: String) -> ExchangeDayFile? {
        guard let data = try? Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: day)),
              case .success(let read) = ExchangeReader.dayFile(data, folder: "Maria", fileName: day + ".json") else { return nil }
        return read.file
    }

    private func sync(_ sessions: [MariaExchangeSession], scores: [MariaExchangeScore] = [], today: String = "2026-11-22",
                      now: String) throws -> Bool {
        try ThaliaExchangeWriter.sync(MariaExchange.facts(from: sessions, scores: scores, timeZone: vienna), source: MariaExchange.source,
                                      appFolder: folder, today: today, now: date(now), timeZone: vienna)
    }

    private func facts(_ sessions: [MariaExchangeSession], scores: [MariaExchangeScore] = [], day: String = "2026-11-22") -> [ExchangeFact] {
        MariaExchange.facts(from: sessions, scores: scores, timeZone: vienna)[day] ?? []
    }

    // MARK: - 1. Facts from neutral records

    func testFactsHaveKindStableIdRefAndDates() throws {
        let first = MariaExchange.facts(from: sampleDay, timeZone: vienna)
        let second = MariaExchange.facts(from: Array(sampleDay.reversed()), timeZone: vienna)
        XCTAssertEqual(first, second, "built twice (in another order) = the same facts")
        let facts = try XCTUnwrap(first["2026-11-22"])
        XCTAssertEqual(facts.count, 4)

        let meditation = try XCTUnwrap(facts.first { $0.id == "session-0F8E2A10-3C4B-4D5E-8F60-718293A4B5C6" })
        XCTAssertEqual(meditation.kind, "habit.done")
        XCTAssertEqual(meditation.ref, "kind-meditation")
        XCTAssertEqual(meditation.refTitle, "Meditation")
        XCTAssertEqual(meditation.title, "Morgenruhe")
        XCTAssertEqual(meditation.origin, "app")
        XCTAssertEqual(meditation.value, 10, "a session carries its minutes")
        XCTAssertEqual(meditation.unit, "min")
        XCTAssertEqual(meditation.at, "2026-11-22T07:10:00+01:00")

        let pause = try XCTUnwrap(facts.first { $0.ref == "kind-break" })
        XCTAssertEqual(pause.refTitle, "Pause")

        for fact in facts {
            XCTAssertTrue(fact.isFromApp)
            XCTAssertTrue(fact.isKnown, fact.id)
            if let at = fact.at {
                XCTAssertNotNil(at.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}([+-]\d{2}:\d{2}|Z)$"#, options: .regularExpression), at)
            }
        }
        let utc = ExchangeDate.string(date("2026-11-22T06:10:00Z"), timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertEqual(utc, "2026-11-22T06:10:00Z")
    }

    func testEveryKindHasAGermanTitle() {
        XCTAssertEqual(MariaExchange.kindTitle("body_scan"), "Body-Scan")
        XCTAssertEqual(MariaExchange.kindTitle("custom"), "Eigene Übung")
        XCTAssertEqual(MariaExchange.kindTitle("break"), "Pause")
        XCTAssertEqual(MariaExchange.kindTitle("something_new"), "something_new", "an unknown kind keeps its raw value")
    }

    // MARK: - 2. Day by time zone

    func testDayFollowsTheTimeZone() {
        XCTAssertEqual(ExchangeDate.day(date("2026-11-22T23:30:00Z"), timeZone: vienna), "2026-11-23")
        let facts = MariaExchange.facts(from: [session("A1", "2026-11-22T23:30:00Z", minutes: 10, kind: .meditation)], timeZone: vienna)
        XCTAssertEqual(Array(facts.keys), ["2026-11-23"])
        XCTAssertEqual(facts["2026-11-23"]?.first { $0.kind == "habit.done" }?.at, "2026-11-23T00:30:00+01:00")
    }

    // MARK: - 3. Write and read back

    func testWrittenFilesReadBack() throws {
        XCTAssertTrue(try sync(sampleDay, now: "2026-11-22T22:30:00+01:00"))
        let data = try Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-22"))
        guard case .success(let read) = ExchangeReader.dayFile(data, folder: "Maria", fileName: "2026-11-22.json") else {
            return XCTFail("day file not readable")
        }
        XCTAssertEqual(read.skipped, [])
        XCTAssertEqual(read.file.source, "maria")
        XCTAssertEqual(read.file.generatedAt, "2026-11-22T22:30:00+01:00")
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("\\/"), "slashes are not escaped")
        XCTAssertFalse(text.contains("\n"), "compact")

        let info = MariaExchange.sourceInfo(appVersion: "1.1.0", now: date("2026-11-22T22:30:00+01:00"), timeZone: vienna)
        XCTAssertTrue(try ThaliaExchangeWriter.writeSource(info, appFolder: folder, timeZone: vienna))
        let source = try Data(contentsOf: ThaliaExchangeWriter.sourceURL(appFolder: folder))
        guard case .success(let readSource) = ExchangeReader.source(source, folder: "Maria") else {
            return XCTFail("source.json not readable")
        }
        XCTAssertEqual(readSource, info)
    }

    // MARK: - 4. Sync in a temporary folder

    func testSyncWritesOnlyWhatChanged() throws {
        let url = BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-22")
        XCTAssertTrue(try sync(sampleDay, now: "2026-11-22T22:30:00+01:00"))
        let first = try Data(contentsOf: url)

        // Unchanged facts: same bytes, same generatedAt.
        XCTAssertFalse(try sync(sampleDay, now: "2026-11-22T23:00:00+01:00"))
        XCTAssertEqual(try Data(contentsOf: url), first)

        // A removed fact: the file without it.
        let fewer = sampleDay.filter { $0.kindRaw != "sleep" }
        XCTAssertTrue(try sync(fewer, now: "2026-11-22T23:05:00+01:00"))
        let file = try XCTUnwrap(dayFile("2026-11-22"))
        XCTAssertFalse(file.facts.contains { $0.ref == "kind-sleep" })
        XCTAssertEqual(file.generatedAt, "2026-11-22T23:05:00+01:00")

        // A day without facts and without a file gets no file.
        XCTAssertFalse(FileManager.default.fileExists(atPath: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-21").path))

        // A day with a file and now without facts: "facts":[].
        XCTAssertTrue(try sync([], now: "2026-11-22T23:10:00+01:00"))
        let empty = try XCTUnwrap(dayFile("2026-11-22"))
        XCTAssertEqual(empty.facts, [])
        XCTAssertTrue(String(decoding: try Data(contentsOf: url), as: UTF8.self).contains("\"facts\":[]"))
    }

    func testOldDayFilesAreRemoved() throws {
        XCTAssertEqual(BinisoftExchange.expiredDayFiles(["2026-09-20.json", "2026-09-21.json", "2026-11-22.json", ".x.json"],
                                                        today: "2026-11-22"), ["2026-09-20.json"])
        let days = BinisoftExchange.daysFolder(appFolder: folder)
        for name in ["2026-09-20.json", "2026-09-21.json", ".x.json"] {
            try BinisoftExchange.write(Data("{}".utf8), to: days.appendingPathComponent(name))
        }
        XCTAssertTrue(try sync([], now: "2026-11-22T08:00:00+01:00"))
        let left = try FileManager.default.contentsOfDirectory(atPath: days.path).sorted()
        XCTAssertEqual(left, [".x.json", "2026-09-21.json"])
    }

    // MARK: - 5. Fixtures

    func testFixturesReadAndOwnOutputHasTheSameForm() throws {
        guard case .success(let theo) = ExchangeReader.dayFile(try fixture("Theo/exchange/days/2026-11-22.json"),
                                                               folder: "Theo", fileName: "2026-11-22.json") else {
            return XCTFail("Theo day file")
        }
        XCTAssertEqual(theo.file.facts.count, 4)
        XCTAssertEqual(theo.skipped, [])
        // Encoded the way Maria writes and read again: the same content.
        guard case .success(let again) = ExchangeReader.dayFile(try theo.file.encoded(), folder: "Theo", fileName: "2026-11-22.json") else {
            return XCTFail("Theo re-encoded")
        }
        XCTAssertEqual(again.file, theo.file)

        guard case .success(let george) = ExchangeReader.dayFile(try fixture("George/exchange/days/2026-11-22.json"),
                                                                 folder: "George", fileName: "2026-11-22.json") else {
            return XCTFail("George day file")
        }
        XCTAssertEqual(george.file.facts.filter(\.isFromApp).count, 2, "the fact from Health is never used")

        guard case .success(let theoSource) = ExchangeReader.source(try fixture("Theo/exchange/source.json"), folder: "Theo") else {
            return XCTFail("Theo source.json")
        }
        XCTAssertEqual(theoSource.refs.count, 2)

        guard case .success(let catalog) = ExchangeReader.catalog(try fixture("Thalia/exchange/catalog.json")) else {
            return XCTFail("catalog.json")
        }
        XCTAssertEqual(catalog.categories.first { $0.key == "3.2" }?.title, "Kunden")

        // Maria's own output for the sample day equals Fixtures/exchange/Maria (apart from generatedAt).
        guard case .success(let expected) = ExchangeReader.dayFile(try fixture("Maria/exchange/days/2026-11-22.json"),
                                                                   folder: "Maria", fileName: "2026-11-22.json") else {
            return XCTFail("Maria day file")
        }
        guard case .success(let expectedMoods) = ExchangeReader.dayFile(try fixture("Maria/exchange/days/2026-11-21.json"),
                                                                        folder: "Maria", fileName: "2026-11-21.json") else {
            return XCTFail("Maria day file with moods and scores")
        }
        XCTAssertEqual(expectedMoods.skipped, [])
        XCTAssertEqual(expectedMoods.file.generatedAt, expected.file.generatedAt)
        XCTAssertTrue(try sync(sampleDay + moodDay, scores: moodDayScores, now: expected.file.generatedAt))
        XCTAssertEqual(dayFile("2026-11-22"), expected.file)
        XCTAssertEqual(dayFile("2026-11-21"), expectedMoods.file)

        guard case .success(let expectedSource) = ExchangeReader.source(try fixture("Maria/exchange/source.json"), folder: "Maria") else {
            return XCTFail("Maria source.json")
        }
        let info = MariaExchange.sourceInfo(appVersion: "1.1.0", now: date(expectedSource.generatedAt), timeZone: vienna)
        XCTAssertEqual(info, expectedSource)
    }

    // MARK: - 6. No Health values

    func testNothingFromAppleHealth() {
        let fromHealth = MariaExchangeSession(uuid: "H1", startedAt: date("2026-11-22T09:00:00+01:00"), durationSeconds: 600,
                                              kindRaw: "meditation", sourceRaw: "health")
        XCTAssertEqual(MariaExchange.facts(from: [fromHealth], timeZone: vienna), [:])
        // Imported journals of other apps (e.g. a CSV) are Maria's own records, not Health.
        let imported = session("I1", "2026-11-22T09:00:00+01:00", minutes: 10, kind: .meditation, source: .insightTimer)
        XCTAssertEqual(MariaExchange.facts(from: [imported], timeZone: vienna)["2026-11-22"]?.count, 2)
        for facts in MariaExchange.facts(from: sampleDay, timeZone: vienna).values {
            XCTAssertTrue(facts.allSatisfy { $0.origin == "app" })
        }
    }

    // MARK: - 7. FNV-1a

    func testFNV1a() {
        XCTAssertEqual(ExchangeHash.hex(""), "cbf29ce484222325")
        XCTAssertEqual(ExchangeHash.hex("a"), "af63dc4c8601ec8c")
        XCTAssertEqual(ExchangeHash.hex("foobar"), "85944171f73967e8")
    }

    // MARK: - 8. Changed, deleted, from another device, switched off

    func testChangedDeletedAndOtherDeviceSessionsLandRight() throws {
        let watch = session("W1", "2026-11-21T19:00:00+01:00", minutes: 4, kind: .breathing, title: "Atmen", source: .watch)
        var sessions = sampleDay + [watch]
        XCTAssertTrue(try sync(sessions, now: "2026-11-22T22:30:00+01:00"))
        XCTAssertEqual(dayFile("2026-11-21")?.facts.map(\.id), ["mindful_min-2026-11-21", "session-W1"],
                       "a session recorded on the watch arrives via sync and is written like any other")

        // Changed: the meditation moved to the day before – both days are rewritten.
        sessions[0].startedAt = date("2026-11-21T07:10:00+01:00")
        XCTAssertTrue(try sync(sessions, now: "2026-11-22T22:40:00+01:00"))
        XCTAssertEqual(dayFile("2026-11-21")?.facts.count, 3)
        XCTAssertEqual(dayFile("2026-11-21")?.facts.first { $0.kind == "value" }?.value, 14)
        XCTAssertEqual(dayFile("2026-11-22")?.facts.first { $0.kind == "value" }?.value, 5)
        XCTAssertFalse(dayFile("2026-11-22")?.facts.contains { $0.id.hasPrefix("session-0F8E") } ?? true)

        // Deleted: the watch session is gone from its day.
        sessions.removeAll { $0.uuid == "W1" }
        XCTAssertTrue(try sync(sessions, now: "2026-11-22T22:50:00+01:00"))
        XCTAssertFalse(dayFile("2026-11-21")?.facts.contains { $0.id == "session-W1" } ?? true)

        // Switched off ("Mit Thalia und Hera teilen" off): no facts – the days that had files are emptied.
        XCTAssertTrue(try ThaliaExchangeWriter.sync([:], source: MariaExchange.source, appFolder: folder, today: "2026-11-22",
                                                   now: date("2026-11-22T23:00:00+01:00"), timeZone: vienna))
        XCTAssertEqual(dayFile("2026-11-21")?.facts, [])
        XCTAssertEqual(dayFile("2026-11-22")?.facts, [])
    }

    func testSourceIsWrittenOnChangeOtherwiseOnceADay() throws {
        let morning = MariaExchange.sourceInfo(appVersion: "1.1.0", now: date("2026-11-22T08:00:00+01:00"), timeZone: vienna)
        XCTAssertTrue(try ThaliaExchangeWriter.writeSource(morning, appFolder: folder, timeZone: vienna))
        let evening = MariaExchange.sourceInfo(appVersion: "1.1.0", now: date("2026-11-22T20:00:00+01:00"), timeZone: vienna)
        XCTAssertFalse(try ThaliaExchangeWriter.writeSource(evening, appFolder: folder, timeZone: vienna), "same day, nothing new")
        let update = MariaExchange.sourceInfo(appVersion: "1.2.0", now: date("2026-11-22T21:00:00+01:00"), timeZone: vienna)
        XCTAssertTrue(try ThaliaExchangeWriter.writeSource(update, appFolder: folder, timeZone: vienna), "a new version: at once")
        let nextDay = MariaExchange.sourceInfo(appVersion: "1.2.0", now: date("2026-11-23T07:00:00+01:00"), timeZone: vienna)
        XCTAssertTrue(try ThaliaExchangeWriter.writeSource(nextDay, appFolder: folder, timeZone: vienna), "the daily heartbeat")
    }

    // MARK: - 9. Maria

    func testAbortedSessionGivesNoFact() {
        let aborted = session("X1", "2026-11-22T10:00:00+01:00", minutes: 8, kind: .meditation, completed: false)
        XCTAssertEqual(MariaExchange.facts(from: [aborted], timeZone: vienna), [:])
    }

    func testSessionOverMidnightBelongsToItsStartDay() {
        let late = session("N1", "2026-11-22T23:50:00+01:00", minutes: 30, kind: .meditation)
        let facts = MariaExchange.facts(from: [late], timeZone: vienna)
        XCTAssertEqual(Array(facts.keys), ["2026-11-22"])
        XCTAssertEqual(facts["2026-11-22"]?.first { $0.kind == "value" }?.value, 30)
    }

    func testMindfulMinutesLeaveOutSleep() throws {
        let facts = try XCTUnwrap(MariaExchange.facts(from: sampleDay, timeZone: vienna)["2026-11-22"])
        let minutes = try XCTUnwrap(facts.first { $0.kind == "value" })
        XCTAssertEqual(minutes.value, 15)
        XCTAssertEqual(minutes.id, "mindful_min-2026-11-22")
        XCTAssertEqual(minutes.ref, "mindful_min")
        XCTAssertEqual(minutes.metric, "mindful_min")
        XCTAssertEqual(minutes.unit, "min")
        XCTAssertEqual(minutes.knownMetric?.agg, .sum)
        XCTAssertEqual(facts.filter { $0.kind == "habit.done" }.count, 3, "sleep still counts as a session")

        // Rounded to one decimal; only sleep: no minutes fact.
        var odd = session("R1", "2026-11-22T09:00:00+01:00", minutes: 0, kind: .meditation)
        odd.durationSeconds = 125
        XCTAssertEqual(MariaExchange.facts(from: [odd], timeZone: vienna)["2026-11-22"]?.first { $0.kind == "value" }?.value, 2.1)
        let sleepOnly = [session("S1", "2026-11-22T22:00:00+01:00", minutes: 60, kind: .sleep)]
        XCTAssertNil(MariaExchange.facts(from: sleepOnly, timeZone: vienna)["2026-11-22"]?.first { $0.kind == "value" })
    }

    func testSourceListsEveryKindAsHabit() throws {
        let info = MariaExchange.sourceInfo(appVersion: "1.1.0", now: date("2026-11-22T08:00:00+01:00"), timeZone: vienna)
        XCTAssertEqual(info.source, "maria")
        XCTAssertEqual(info.app, "Maria")
        XCTAssertEqual(info.refs.count, PracticeKind.allCases.count)
        XCTAssertTrue(info.refs.allSatisfy { $0.kind == "habit" })
        let titles = Dictionary(uniqueKeysWithValues: info.refs.map { ($0.id, $0.title) })
        let expected = [
            "kind-meditation": "Meditation", "kind-breathing": "Atmung", "kind-mindfulness": "Achtsamkeit",
            "kind-body_scan": "Body-Scan", "kind-prayer": "Gebet", "kind-break": "Pause", "kind-anchor": "Anker",
            "kind-sleep": "Schlaf", "kind-focus": "Fokus", "kind-movement": "Bewegung", "kind-timer": "Timer",
            "kind-custom": "Eigene Übung",
        ]
        for (id, title) in expected { XCTAssertEqual(titles[id], title, id) }
        // The twelve kinds of the task plus visualization and routine, which Maria has had since.
        XCTAssertEqual(titles["kind-visualization"], "Visualisierung")
        XCTAssertEqual(titles["kind-routine"], "Routine")
        XCTAssertEqual(Set(titles.keys), Set(expected.keys).union(["kind-visualization", "kind-routine"]))
        XCTAssertEqual(BinisoftExchange.sourceID("Maria"), "maria")
    }

    // MARK: - 10. Hera's order: minutes per session, moods, Mind and Soul (docs/THALIA_EXCHANGE.md)

    func testHabitDoneCarriesTheSessionMinutes() throws {
        let day = facts(sampleDay)
        let byRef = Dictionary(uniqueKeysWithValues: day.filter { $0.kind == "habit.done" }.map { ($0.ref, $0) })
        XCTAssertEqual(byRef["kind-meditation"]?.value, 10)
        XCTAssertEqual(byRef["kind-break"]?.value, 5)
        XCTAssertEqual(byRef["kind-sleep"]?.value, 60, "sleep keeps its minutes on the session, only mindful_min leaves it out")
        XCTAssertTrue(byRef.values.allSatisfy { $0.unit == "min" })
        XCTAssertEqual(day.first { $0.id == "mindful_min-2026-11-22" }?.value, 15, "mindful_min unchanged")
        XCTAssertEqual(day.filter { $0.kind == "habit.done" }.count, 3)

        // One decimal: 125 s = 2.1 min; 0 s and 2 s (0.0 after rounding) carry no value and no unit.
        var odd = session("R1", "2026-11-22T09:00:00+01:00", minutes: 0, kind: .meditation)
        odd.durationSeconds = 125
        let rounded = try XCTUnwrap(facts([odd]).first { $0.kind == "habit.done" })
        XCTAssertEqual(rounded.value, 2.1)
        XCTAssertEqual(rounded.unit, "min")
        for seconds in [0, 2, -30, Double.nan, Double.infinity] {
            var short = session("Z1", "2026-11-22T09:00:00+01:00", minutes: 0, kind: .breathing)
            short.durationSeconds = seconds
            let fact = try XCTUnwrap(facts([short]).first { $0.kind == "habit.done" }, "\(seconds)")
            XCTAssertNil(fact.value, "\(seconds)")
            XCTAssertNil(fact.unit, "\(seconds)")
            XCTAssertEqual(fact.id, "session-Z1", "the session itself still counts")
            XCTAssertNil(facts([short]).first { $0.kind == "value" }, "no minutes, no mindful_min (\(seconds))")
        }
        XCTAssertEqual(MariaExchange.minutes(of: odd), 2.1)

        // A morning routine carries its minutes too (Hera filters by kind); mindful_min still leaves it out.
        let routine = facts([session("RT1", "2026-11-22T06:30:00+01:00", minutes: 12, kind: .routine)])
        XCTAssertEqual(routine.first { $0.kind == "habit.done" }?.value, 12)
        XCTAssertNil(routine.first { $0.kind == "value" })
    }

    func testMoodsBeforeAndAfterASession() throws {
        let breathing = session("0F3A0000-0000-4000-8000-000000000001", "2026-11-22T12:45:00+01:00", minutes: 5.5,
                                kind: .breathing, title: "Vier-Sieben-Acht", before: 2, after: 4)
        let day = facts([breathing])
        XCTAssertEqual(day.map(\.id), ["mindful_min-2026-11-22", "mood_before-0F3A0000-0000-4000-8000-000000000001",
                                       "session-0F3A0000-0000-4000-8000-000000000001", "mood_after-0F3A0000-0000-4000-8000-000000000001"])
        let before = try XCTUnwrap(day.first { $0.metric == "mood_before" })
        XCTAssertEqual(before.kind, "value")
        XCTAssertEqual(before.value, 2)
        XCTAssertEqual(before.at, "2026-11-22T12:45:00+01:00", "at = the start")
        XCTAssertEqual(before.ref, "kind-breathing", "ref = the session's ref")
        XCTAssertEqual(before.refTitle, "Atmung")
        XCTAssertEqual(before.title, "Stimmung davor")
        XCTAssertNil(before.unit)
        XCTAssertEqual(before.origin, "app")
        let after = try XCTUnwrap(day.first { $0.metric == "mood_after" })
        XCTAssertEqual(after.value, 4)
        XCTAssertEqual(after.at, "2026-11-22T12:50:30+01:00", "at = the end")
        XCTAssertEqual(after.title, "Stimmung danach")
        XCTAssertEqual(after.ref, "kind-breathing")
        XCTAssertEqual(after.refTitle, "Atmung")
        XCTAssertEqual(after.id, "mood_after-" + breathing.uuid)
        XCTAssertEqual(day.first { $0.kind == "habit.done" }?.value, 5.5)
        XCTAssertEqual(MariaExchange.moodBeforeMetric, "mood_before")
        XCTAssertEqual(MariaExchange.moodAfterMetric, "mood_after")
    }

    /// The JSON sample of Hera's order (docs/SISTER-APPS.md in Hera), written by Maria.
    func testHeraOrderSampleIsWhatMariaWrites() throws {
        let sample = #"""
        {"v":1,"source":"maria","day":"2026-11-22","generatedAt":"2026-11-22T12:52:00+01:00","facts":[
         {"id":"mindful_min-2026-11-22","kind":"value","metric":"mindful_min","value":5.5,"unit":"min","ref":"mindful_min","refTitle":"Achtsame Minuten","origin":"app"},
         {"id":"mood_before-0f3a0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_before","value":2,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung davor","at":"2026-11-22T12:45:00+01:00","origin":"app"},
         {"id":"session-0f3a0000-0000-4000-8000-000000000001","kind":"habit.done","ref":"kind-breathing","refTitle":"Atmung","title":"Vier-Sieben-Acht","value":5.5,"unit":"min","at":"2026-11-22T12:45:00+01:00","origin":"app"},
         {"id":"mood_after-0f3a0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_after","value":4,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung danach","at":"2026-11-22T12:50:30+01:00","origin":"app"}]}
        """#
        guard case .success(let expected) = ExchangeReader.dayFile(Data(sample.utf8), folder: "Maria", fileName: "2026-11-22.json") else {
            return XCTFail("Hera's sample")
        }
        let breathing = session("0f3a0000-0000-4000-8000-000000000001", "2026-11-22T12:45:00+01:00", minutes: 5.5,
                                kind: .breathing, title: "Vier-Sieben-Acht", before: 2, after: 4)
        XCTAssertTrue(try sync([breathing], now: expected.file.generatedAt))
        XCTAssertEqual(dayFile("2026-11-22"), expected.file)
    }

    func testMoodsOnlyWhenChosen() {
        func moods(_ before: Int, _ after: Int, completed: Bool = true, source: LogSource = .maria) -> [String] {
            facts([session("M1", "2026-11-22T08:00:00+01:00", minutes: 10, kind: .meditation, completed: completed,
                           source: source, before: before, after: after)])
                .compactMap(\.metric).filter { $0.hasPrefix("mood_") }
        }
        XCTAssertEqual(moods(0, 0), [], "no mood chosen: no mood facts")
        XCTAssertEqual(moods(3, 0), ["mood_before"], "only before")
        XCTAssertEqual(moods(0, 5), ["mood_after"], "only after")
        XCTAssertEqual(moods(1, 5), ["mood_before", "mood_after"])
        for outside in [-1, 6, 7, 100] {
            XCTAssertEqual(moods(outside, outside), [], "\(outside) is not on the scale")
        }
        XCTAssertEqual(moods(2, 4, completed: false), [], "an aborted session gives nothing")
        let fromHealth = MariaExchangeSession(uuid: "H1", startedAt: date("2026-11-22T09:00:00+01:00"), durationSeconds: 600,
                                              kindRaw: "meditation", sourceRaw: "health", moodBefore: 2, moodAfter: 4)
        XCTAssertEqual(MariaExchange.facts(from: [fromHealth], timeZone: vienna), [:], "nothing from Apple Health")
        XCTAssertEqual(MariaExchange.mood(0), nil)
        XCTAssertEqual(MariaExchange.mood(5), 5)
    }

    func testMoodAfterMidnightStaysInTheStartDayFile() throws {
        let late = session("N2", "2026-11-22T23:50:00+01:00", minutes: 30, kind: .meditation, before: 3, after: 4)
        let all = MariaExchange.facts(from: [late], timeZone: vienna)
        XCTAssertEqual(Array(all.keys), ["2026-11-22"])
        let after = try XCTUnwrap(all["2026-11-22"]?.first { $0.metric == "mood_after" })
        XCTAssertEqual(after.at, "2026-11-23T00:20:00+01:00")
        XCTAssertEqual(all["2026-11-22"]?.last?.id, "mood_after-N2", "sorted by time, after the session")

        XCTAssertTrue(try sync([late], today: "2026-11-23", now: "2026-11-23T00:30:00+01:00"))
        XCTAssertEqual(dayFile("2026-11-22")?.facts.first { $0.metric == "mood_after" }?.at, "2026-11-23T00:20:00+01:00")
        XCTAssertFalse(FileManager.default.fileExists(atPath: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-23").path),
                       "the next day gets no file for it")
    }

    func testMindAndSoulScores() throws {
        let scores = [
            MariaExchangeScore(day: "2026-11-22", mind: 72, soul: 64),
            MariaExchangeScore(day: "2026-11-20", mind: 140, soul: -5),
            MariaExchangeScore(day: "2026-11-19", mind: nil, soul: 50),
            MariaExchangeScore(day: "2026-11-18", mind: nil, soul: nil),
            MariaExchangeScore(day: "not-a-day", mind: 50, soul: 50),
            MariaExchangeScore(day: "2026-02-30", mind: 50, soul: 50),
        ]
        let all = MariaExchange.facts(from: [], scores: scores, timeZone: vienna)
        XCTAssertEqual(Set(all.keys), ["2026-11-22", "2026-11-20", "2026-11-19"], "days without sessions still get their scores")

        let today = try XCTUnwrap(all["2026-11-22"])
        XCTAssertEqual(today.map(\.id), ["mind_score-2026-11-22", "soul_score-2026-11-22"])
        let mind = today[0]
        XCTAssertEqual(mind.kind, "value")
        XCTAssertEqual(mind.metric, "mind_score")
        XCTAssertEqual(mind.ref, "mind_score")
        XCTAssertEqual(mind.refTitle, "Mind-Wert")
        XCTAssertEqual(mind.value, 72)
        XCTAssertNil(mind.unit)
        XCTAssertNil(mind.at, "no time: a recalculation doesn't change the file")
        XCTAssertNil(mind.title)
        XCTAssertEqual(mind.origin, "app")
        XCTAssertEqual(today[1].metric, "soul_score")
        XCTAssertEqual(today[1].refTitle, "Soul-Wert")
        XCTAssertEqual(today[1].value, 64)

        XCTAssertEqual(all["2026-11-20"]?.map(\.value), [100, 0], "clamped to 0…100")
        XCTAssertEqual(all["2026-11-19"]?.map(\.id), ["soul_score-2026-11-19"], "an unknown number is left out, never 0")
        for facts in all.values {
            XCTAssertTrue(facts.allSatisfy { $0.value == $0.value?.rounded() }, "whole numbers")
        }

        // Between the other facts of a day: mind_score, mindful_min, soul_score, then the sessions by time.
        let mixed = facts(sampleDay, scores: [MariaExchangeScore(day: "2026-11-22", mind: 50, soul: 60)])
        XCTAssertEqual(Array(mixed.prefix(3).map(\.id)), ["mind_score-2026-11-22", "mindful_min-2026-11-22", "soul_score-2026-11-22"])

        // Written and switched off; a future day is never written.
        let future = MariaExchangeScore(day: "2026-11-23", mind: 40, soul: 40)
        XCTAssertTrue(try sync([], scores: scores + [future], now: "2026-11-22T21:00:00+01:00"))
        XCTAssertEqual(dayFile("2026-11-20")?.facts.map(\.value), [100, 0])
        XCTAssertFalse(FileManager.default.fileExists(atPath: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-23").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-18").path))
        XCTAssertTrue(try ThaliaExchangeWriter.sync([:], source: MariaExchange.source, appFolder: folder, today: "2026-11-22",
                                                   now: date("2026-11-22T21:10:00+01:00"), timeZone: vienna))
        XCTAssertEqual(dayFile("2026-11-22")?.facts, [])
        XCTAssertEqual(dayFile("2026-11-19")?.facts, [])
    }

    func testSameInputSameBytes() throws {
        let sessions = sampleDay + moodDay + [session("W2", "2026-11-20T19:00:00+01:00", minutes: 4, kind: .breathing, before: 1, after: 3)]
        let scores = moodDayScores + [MariaExchangeScore(day: "2026-11-22", mind: 55, soul: nil),
                                      MariaExchangeScore(day: "2026-11-22", mind: 60, soul: 70)]
        let first = MariaExchange.facts(from: sessions, scores: scores, timeZone: vienna)
        let second = MariaExchange.facts(from: Array(sessions.reversed()), scores: Array(scores.reversed()), timeZone: vienna)
        XCTAssertEqual(first, second, "built twice, in another order: the same facts")
        XCTAssertEqual(first["2026-11-22"]?.first { $0.metric == "mind_score" }?.value, 60, "a doubled day keeps the higher number")
        XCTAssertEqual(first["2026-11-22"]?.first { $0.metric == "soul_score" }?.value, 70)
        for (day, facts) in first {
            let a = try ExchangeDayFile(source: "maria", day: day, generatedAt: "2026-11-22T22:30:00+01:00", facts: facts).encoded()
            let b = try ExchangeDayFile(source: "maria", day: day, generatedAt: "2026-11-22T22:30:00+01:00",
                                        facts: ThaliaExchangeWriter.sorted(Array(facts.reversed()))).encoded()
            XCTAssertEqual(a, b, day)
        }
        XCTAssertTrue(try sync(sessions, scores: scores, now: "2026-11-22T22:30:00+01:00"))
        XCTAssertFalse(try sync(Array(sessions.reversed()), scores: Array(scores.reversed()), now: "2026-11-22T23:30:00+01:00"),
                       "a second run writes nothing")
    }

    func testNewFactsReadBackLikeHeraAndThaliaRead() throws {
        XCTAssertTrue(try sync(sampleDay + moodDay, scores: moodDayScores, now: "2026-11-22T22:30:00+01:00"))
        for day in ["2026-11-21", "2026-11-22"] {
            let data = try Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: day))
            guard case .success(let read) = ExchangeReader.dayFile(data, folder: "Maria", fileName: day + ".json") else {
                return XCTFail(day)
            }
            XCTAssertEqual(read.skipped, [], day)
            XCTAssertTrue(read.file.facts.allSatisfy(\.isFromApp), day)
            for fact in read.file.facts {
                let newMetric = [MariaExchange.moodBeforeMetric, MariaExchange.moodAfterMetric, MariaExchange.mindScoreMetric,
                                 MariaExchange.soulScoreMetric].contains(fact.metric ?? "")
                XCTAssertEqual(fact.isKnown, !newMetric, "Thalia keeps the new metrics as unknown: \(fact.id)")
                XCTAssertNotNil(fact.knownKind, fact.id)
            }
        }
        // None of the new metric names is in Thalia's table (that file is copied verbatim, never edited).
        for metric in [MariaExchange.moodBeforeMetric, MariaExchange.moodAfterMetric, MariaExchange.mindScoreMetric,
                       MariaExchange.soulScoreMetric] {
            XCTAssertNil(ExchangeMetric.named(metric), metric)
        }
        XCTAssertEqual(ExchangeMetric.named("mindful_min")?.agg, .sum)
    }

    func testNotesAndPrivateTextNeverGoOut() throws {
        // The exchange types have no field for a note or any other text of the person.
        let sessionFields = Mirror(reflecting: moodDay[0]).children.compactMap(\.label)
        XCTAssertEqual(Set(sessionFields), ["uuid", "startedAt", "durationSeconds", "kindRaw", "title", "completed", "sourceRaw",
                                            "moodBefore", "moodAfter"])
        let scoreFields = Mirror(reflecting: moodDayScores[0]).children.compactMap(\.label)
        XCTAssertEqual(scoreFields, ["day", "mind", "soul"])

        // A marker hidden where only a day belongs is dropped with its score; nothing of it reaches the files.
        let marker = "PRIVATE-MARKER-7Q"
        let scores = moodDayScores + [MariaExchangeScore(day: marker, mind: 10, soul: 10),
                                      MariaExchangeScore(day: "2026-11-22 " + marker, mind: 10, soul: 10)]
        XCTAssertTrue(try sync(sampleDay + moodDay, scores: scores, now: "2026-11-22T22:30:00+01:00"))
        let days = BinisoftExchange.daysFolder(appFolder: folder)
        let names = try FileManager.default.contentsOfDirectory(atPath: days.path).sorted()
        XCTAssertEqual(names, ["2026-11-21.json", "2026-11-22.json"])
        for name in names {
            let text = String(decoding: try Data(contentsOf: days.appendingPathComponent(name)), as: UTF8.self)
            XCTAssertFalse(text.contains(marker), name)
            XCTAssertFalse(text.lowercased().contains("note"), name)
            XCTAssertFalse(text.contains("\"origin\":\"health\""), name)
        }
    }

    func testABusyDayStaysSmall() throws {
        let start = date("2026-11-22T06:00:00+01:00")
        let kinds = PracticeKind.allCases
        var sessions: [MariaExchangeSession] = []
        for index in 0..<50 {
            let number = String(index)
            let uuid = "5E550000-0000-4000-8000-" + String(repeating: "0", count: 12 - number.count) + number
            let startedAt = start.addingTimeInterval(Double(index) * 900)
            let kind: String = kinds[index % kinds.count].rawValue
            let before: Int = 1 + index % 5
            let after: Int = 5 - index % 5
            sessions.append(MariaExchangeSession(uuid: uuid, startedAt: startedAt, durationSeconds: 600, kindRaw: kind,
                                                 title: String(repeating: "Atem ", count: 20), moodBefore: before, moodAfter: after))
        }
        let day = facts(sessions, scores: [MariaExchangeScore(day: "2026-11-22", mind: 70, soul: 60)])
        XCTAssertEqual(day.count, 50 * 3 + 3)
        let data = try ExchangeDayFile(source: "maria", day: "2026-11-22", generatedAt: "2026-11-22T22:30:00+01:00", facts: day).encoded()
        XCTAssertLessThan(data.count, 64 * 1024, "far under Hera's 256 KB limit")
    }
}
