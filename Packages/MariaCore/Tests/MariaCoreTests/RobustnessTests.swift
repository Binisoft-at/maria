import Foundation
import XCTest
@testable import MariaCore

/// Guards against data that crashed, hung or wiped something: non-finite numbers, JSON from another app
/// version (synced through iCloud or sent to the watch), spreadsheets and journals from other time zones.
final class RobustnessTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    // MARK: TimeCode and Timeline

    func testTimeCodeRejectsEndlessDurations() {
        XCTAssertNil(TimeCode.parse("inf:00"))
        XCTAssertNil(TimeCode.parse(String(repeating: "9", count: 400) + ":00"))
        XCTAssertNil(TimeCode.parse(String(repeating: "9", count: 400) + " min"))
        XCTAssertEqual(TimeCode.parse("8 Min. 15 Sek."), 495)
        XCTAssertEqual(TimeCode.parse("1:02:03"), 3723)
    }

    func testTimeCodeFormatsAnyValueWithoutTrapping() {
        XCTAssertEqual(TimeCode.clock(.infinity), "0:00")
        XCTAssertEqual(TimeCode.clock(.nan), "0:00")
        XCTAssertEqual(TimeCode.clock(-5), "0:00")
        XCTAssertEqual(TimeCode.clock(1e300), TimeCode.clock(TimeCode.displayLimit))
        XCTAssertEqual(TimeCode.short(.nan), "0 s")
        XCTAssertEqual(TimeCode.short(-.infinity), "0 s")
        XCTAssertEqual(TimeCode.minutes(.infinity), "<1 min")
        XCTAssertEqual(TimeCode.minutes(.nan), "<1 min")
        XCTAssertEqual(TimeCode.minutes(90), "2 min")
    }

    func testIntervalBellsAreCapped() {
        let spec = PracticeSpec(id: "long", title: "Long", segments: [
            Segment(kind: .rest, title: "Rest", duration: 100_000_000, bell: BellPlan(interval: 5)),
        ])
        let strikes = Timeline(spec: spec).events.filter { $0.kind == .bell(.strike) }
        XCTAssertEqual(strikes.count, Timeline.maxIntervalBells)
    }

    // MARK: Lenient decoding

    func testSegmentsFromANewerVersionStillDecode() throws {
        let json = """
        [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"levitate","title":"Float","duration":30,"text":"Hello",
          "style":"whisper","bell":{"atStart":true,"atEnd":false}},
         {"title":"Bare","duration":-4}]
        """
        let segments = try decode([Segment].self, json)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].id.uuidString, "6F9619FF-8B86-D011-B42D-00C04FC964FF")
        XCTAssertEqual(segments[0].kind, .speak)
        XCTAssertEqual(segments[0].title, "Float")
        XCTAssertEqual(segments[0].duration, 30)
        XCTAssertEqual(segments[0].text, "Hello")
        XCTAssertNil(segments[0].style)
        XCTAssertTrue(segments[0].bell.atStart)
        XCTAssertEqual(segments[1].title, "Bare")
        XCTAssertEqual(segments[1].duration, 0)
        XCTAssertEqual(segments[1].bell, .off)

        let original = [
            Segment(kind: .breathe, title: "Box", duration: 64, text: "In", caption: "Square", breath: .box,
                    bell: BellPlan(atStart: true, interval: 16), style: .calm),
            Segment(kind: .rest, title: "Rest", duration: 30),
        ]
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode([Segment].self, from: data), original)
    }

    func testRoutineHistorySurvivesUnknownValues() throws {
        let json = """
        [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","routineID":"morning","startedAt":0,"seconds":300,"device":"Phone",
          "steps":[{"stepID":"float","kind":"levitate","effect":"lightness","title":"Float","start":0,"seconds":60,
                    "status":"maybe","holds":[30,"x"]},
                   {"stepID":"water","kind":"check","effect":"water","title":"Water","start":60,"seconds":20,"target":30,
                    "status":"skipped","breaths":0}]},
         {"seconds":"long"}]
        """
        let runs = try decode([RoutineRun].self, json)
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs[0].device, "Phone")
        XCTAssertEqual(runs[0].seconds, 300)
        XCTAssertEqual(runs[0].steps.count, 2)
        let unknown = runs[0].steps[0]
        XCTAssertEqual(unknown.stepID, "float")
        XCTAssertEqual(unknown.kind, .check)
        XCTAssertEqual(unknown.effect, .other)
        XCTAssertEqual(unknown.status, .done)
        XCTAssertEqual(unknown.seconds, 60)
        XCTAssertEqual(unknown.holds, [])
        XCTAssertNil(unknown.target)
        XCTAssertEqual(runs[0].steps[1].effect, .water)
        XCTAssertEqual(runs[0].steps[1].status, .skipped)
        XCTAssertEqual(runs[0].steps[1].target, 30)
        XCTAssertEqual(runs[1].routineID, Routine.morningID)
        XCTAssertEqual(runs[1].seconds, 0)
        XCTAssertTrue(runs[1].steps.isEmpty)

        let run = RoutineRun(routineID: "evening", startedAt: Date(timeIntervalSince1970: 1_800_000_000), seconds: 900, steps: [
            RoutineStepResult(stepID: "plank", kind: .challenge, effect: .plank, title: "Plank", start: 10, seconds: 75, target: 60,
                              status: .done),
            RoutineStepResult(stepID: "breathing", kind: .breathing, effect: .wimHof, title: "Breathing", start: 100, seconds: 600,
                              status: .done, breaths: 60, holds: [45, 70]),
        ], device: "Watch")
        let data = try JSONEncoder().encode([run])
        XCTAssertEqual(try JSONDecoder().decode([RoutineRun].self, from: data), [run])
    }

    func testSettingsFromAnotherVersionDecode() throws {
        XCTAssertEqual(try decode(BreathingOptions.self, "{}"), .standard)
        let options = try decode(BreathingOptions.self, #"{"mode":"turbo","cycles":[3,4]}"#)
        XCTAssertEqual(options.mode, .guided)
        XCTAssertEqual(options.cycles, [3, 4])
        let quick = BreathingOptions(mode: .quick, cycles: [0, 5])
        XCTAssertEqual(try JSONDecoder().decode(BreathingOptions.self, from: JSONEncoder().encode(quick)), quick)

        let voice = try decode(VoiceSetup.self, #"{"primaryVoiceID":"voice-a","defaultChoice":"robot","usesElevenLabs":true}"#)
        XCTAssertEqual(voice.primaryVoiceID, "voice-a")
        XCTAssertEqual(voice.defaultChoice, .primary)
        XCTAssertTrue(voice.usesElevenLabs)
        XCTAssertEqual(voice.alternateVoiceID, "")
        XCTAssertEqual(voice.appleVoiceID, "")
        let setup = VoiceSetup(primaryVoiceID: "a", alternateVoiceID: "b", modelID: "m", usesElevenLabs: true, defaultChoice: .apple, appleVoiceID: "x")
        XCTAssertEqual(try JSONDecoder().decode(VoiceSetup.self, from: JSONEncoder().encode(setup)), setup)
    }

    // MARK: Insights and heart rate

    func testStreakAcrossDaylightSavingAndDuplicates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        func at(_ month: Int, _ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
        }
        // Clocks go forward on 29 March 2026 and back on 25 October 2026 there.
        let spring: Set<Date> = [at(3, 27, 8), at(3, 28, 22), at(3, 29, 8), at(3, 29, 21), at(3, 30, 7), at(4, 2, 9)]
        XCTAssertEqual(Insights.currentStreak(days: spring, today: at(3, 30, 12), calendar: calendar), 4,
                       "two sessions on one day count once, later days don't count")
        XCTAssertEqual(Insights.currentStreak(days: spring, today: at(3, 31, 12), calendar: calendar), 4, "today is still open")
        XCTAssertEqual(Insights.currentStreak(days: spring, today: at(4, 1, 12), calendar: calendar), 0)
        let autumn: Set<Date> = [at(10, 24, 23), at(10, 25, 0), at(10, 26, 6)]
        XCTAssertEqual(Insights.currentStreak(days: autumn, today: at(10, 26, 20), calendar: calendar), 3)

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let today = Date(timeIntervalSince1970: 1_800_000_000)
        let days = Set((0..<400).map { utc.date(byAdding: .day, value: -$0, to: today)! })
        XCTAssertEqual(Insights.currentStreak(days: days, today: today, calendar: utc), 400)
        XCTAssertEqual(Insights.currentStreak(days: days, today: utc.date(byAdding: .day, value: 2, to: today)!, calendar: utc), 0)

        XCTAssertTrue(Insights.series([:], days: -1).isEmpty)
        XCTAssertTrue(Insights.series([:], days: 0).isEmpty)
    }

    func testHeartRateIgnoresBrokenTimestamps() throws {
        let readings = [
            HeartRateSample(t: .nan, bpm: 90),
            HeartRateSample(t: .infinity, bpm: 95),
            HeartRateSample(t: 0, bpm: 60),
            HeartRateSample(t: 30, bpm: 70),
        ]
        let summary = try XCTUnwrap(HeartRateSummary.make(readings, duration: 30))
        XCTAssertEqual(summary.samples.count, 2)
        XCTAssertEqual(summary.start, 60)
        XCTAssertEqual(summary.end, 70)
        XCTAssertEqual(summary.high, 70)
    }

    // MARK: CSV

    func testGermanSpreadsheetLog() throws {
        let csv = """
        type;title;kind;duration;date
        log;Quiet sit;meditation;7,5;2026-11-30T07:15:00.000
        log;Walk;movement;12;30.11.2026 18:00
        """
        let result = MariaCSV.parse(csv)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertEqual(result.bundle.logs.map(\.duration), [450, 720])
        XCTAssertEqual(result.bundle.logs.first?.date, MariaCSV.parseDate("2026-11-30T07:15"))

        let clock = try XCTUnwrap(MariaCSV.parseClockTime("07:30 Uhr"))
        XCTAssertEqual(clock.0, 7)
        XCTAssertEqual(clock.1, 30)
        XCTAssertEqual(MariaCSV.parseClockTime("19.45 Uhr")?.0, 19)
        XCTAssertEqual(MariaCSV.parseClockTime("19.45 Uhr")?.1, 45)
        XCTAssertEqual(MariaCSV.parseClockTime("7 pm")?.0, 19)
    }

    func testJournalDatesKeepTheirMomentAcrossTimeZones() throws {
        let moment = Date(timeIntervalSince1970: 1_800_000_000)
        let text = MariaCSV.formatDate(moment, timeZone: TimeZone(identifier: "Europe/Vienna")!)
        XCTAssertEqual(text, "2027-01-15T09:00:00+01:00")
        XCTAssertEqual(MariaCSV.parseDate(text, timeZone: TimeZone(identifier: "America/New_York")!), moment)

        let log = LogSpec(date: moment, duration: 600, title: "Evening sit", kind: .meditation,
                          note: "First line\r\nsecond, with \"quotes\"", source: .maria)
        let reparsed = MariaCSV.parse(MariaCSV.export(ImportBundle(logs: [log])))
        XCTAssertTrue(reparsed.errors.isEmpty, "\(reparsed.errors)")
        let back = try XCTUnwrap(reparsed.bundle.logs.first)
        XCTAssertEqual(back.date, moment)
        XCTAssertEqual(back.duration, 600)
        XCTAssertEqual(back.title, "Evening sit")
        XCTAssertEqual(back.note, "First line\nsecond, with \"quotes\"")
        XCTAssertEqual(back.source, .maria)
    }

    func testCSVQuotesLineBreaksAndOuterWhitespace() {
        XCTAssertEqual(CSV.escape("a\r\nb"), "\"a\r\nb\"")
        XCTAssertEqual(CSV.escape("\tindented"), "\"\tindented\"")
        XCTAssertEqual(CSV.escape("trailing "), "\"trailing \"")
        XCTAssertEqual(CSV.escape("plain words"), "plain words")
        let records = CSV.parse(CSV.serialize([["\tindented", "trailing ", "a\r\nb"]]), delimiter: ",")
        XCTAssertEqual(records.first?.fields, ["\tindented", "trailing ", "a\nb"])
    }

    // MARK: Prayer parts

    func testPrayerPartDurations() {
        XCTAssertEqual(PrayerText.splitDuration("Opening (20 s)").title, "Opening")
        XCTAssertEqual(PrayerText.splitDuration("Opening (20 s)").seconds, 20)
        XCTAssertEqual(PrayerText.splitDuration("Reading (2 min)").seconds, 120)
        XCTAssertEqual(PrayerText.splitDuration("Reading (2 min)").title, "Reading")
        XCTAssertEqual(PrayerText.splitDuration("Reading (1:30)").seconds, 90)
        XCTAssertEqual(PrayerText.splitDuration("Reading (1 Min. 30 Sek.)").seconds, 90)
        XCTAssertNil(PrayerText.splitDuration("Song (verse two)").seconds)
        XCTAssertEqual(PrayerText.splitDuration("Song (verse two)").title, "Song (verse two)")
        XCTAssertNil(PrayerText.splitDuration("Long (2 h)").seconds, "more than an hour is no part length")
    }

    // MARK: Bell synthesis

    func testBellMatchesTheDirectFormula() {
        let sampleRate = 8_000.0, duration = 2.0, fundamental = 220.0, brightness = 0.7
        let fast = BellSynth.render(fundamental: fundamental, duration: duration, sampleRate: sampleRate, brightness: brightness)

        // The formula as it was computed before: sin and exp for every partial and sample.
        var reference = [Float](repeating: 0, count: Int(duration * sampleRate))
        let partials: [(ratio: Double, gain: Double, decay: Double, beat: Double)] = [
            (1.0, 1.0, duration * 0.55, 0.6),
            (2.76, 0.55 * brightness, duration * 0.35, 1.1),
            (5.40, 0.28 * brightness, duration * 0.2, 1.7),
            (8.93, 0.12 * brightness, duration * 0.12, 2.3),
            (13.34, 0.05 * brightness, duration * 0.07, 3.1),
        ]
        let attack = 0.006 * sampleRate
        for i in reference.indices {
            let t = Double(i) / sampleRate
            var v = 0.0
            for p in partials {
                let f = fundamental * p.ratio
                let envelope = exp(-t / max(p.decay, 0.01))
                let wave = sin(2 * Double.pi * f * t) + 0.6 * sin(2 * Double.pi * (f + p.beat) * t)
                v += p.gain * envelope * wave / 1.6
            }
            let a = Double(i) < attack ? Double(i) / attack : 1
            reference[i] = Float(v * a)
        }
        BellSynth.normalize(&reference, peak: 0.8)
        BellSynth.fadeTail(&reference, sampleRate: sampleRate)

        XCTAssertEqual(fast.count, reference.count)
        var worst: Float = 0
        for (a, b) in zip(fast, reference) { worst = max(worst, abs(a - b)) }
        XCTAssertLessThan(worst, 1e-5)

        XCTAssertTrue(BellSynth.render(duration: 0).isEmpty)
        XCTAssertTrue(BellSynth.render(duration: -1).isEmpty)
        XCTAssertTrue(BellSynth.render(duration: .nan).isEmpty)
    }
}
