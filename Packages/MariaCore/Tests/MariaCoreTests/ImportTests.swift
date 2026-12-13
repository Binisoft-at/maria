import XCTest
@testable import MariaCore

final class ImportTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testSeedLibraryImportsCleanly() {
        let result = MariaCSV.parse(SeedLibrary.csv)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertTrue(result.warnings.isEmpty, "\(result.warnings.map(\.message))")
        XCTAssertGreaterThanOrEqual(result.bundle.practices.count, 20)
        XCTAssertGreaterThanOrEqual(result.bundle.situations.count, 6)

        let ids = Set(result.bundle.practices.map(\.id))
        for situation in result.bundle.situations {
            for ref in situation.practiceIDs {
                XCTAssertTrue(ids.contains(ref), "\(situation.title) → \(ref)")
            }
        }
    }

    func testUltraRestShortMatchesProtocol() throws {
        let result = MariaCSV.parse(SeedLibrary.csv)
        let short = try XCTUnwrap(result.bundle.practices.first { $0.id == "ultra-rest-short" })
        XCTAssertEqual(short.kind, .breakProtocol)
        XCTAssertEqual(short.segments.map(\.title), ["Next step on paper", "Release", "Passive awareness", "Simply rest", "Workout"])
        // 15 s preparation + 3 min Ultra-Rest + 5 min workout.
        XCTAssertEqual(short.duration, 15 + 180 + 300)
        XCTAssertEqual(short.segments.map(\.duration), [15, 30, 120, 30, 300])
        XCTAssertEqual(short.segments.last?.kind, .activity)
        XCTAssertEqual(short.cues.count, 5)
        XCTAssertGreaterThanOrEqual(short.notes.count, 5)
        XCTAssertTrue(PracticeValidator.warnings(for: short).isEmpty)

        let long = try XCTUnwrap(result.bundle.practices.first { $0.id == "ultra-rest-long" })
        XCTAssertEqual(long.duration, 15 + 360 + 600)
        XCTAssertEqual(long.segments.map(\.title), ["Next step on paper", "Release", "Body scan", "Do nothing", "Defuse", "Rest & return", "Workout"])
    }

    func testExampleFromPromptParses() throws {
        let result = MariaCSV.parse(AIPrompt.exampleCSV)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        let practice = try XCTUnwrap(result.bundle.practices.first)
        XCTAssertEqual(practice.id, "two-minute-reset")
        XCTAssertEqual(practice.duration, 120)
        XCTAssertEqual(practice.segments[1].kind, .breathe)
        XCTAssertEqual(practice.segments[1].breath, .longExhale)
        XCTAssertEqual(practice.cues.first?.at, 55)
        XCTAssertEqual(practice.notes.first?.title, "Why it works")
        XCTAssertEqual(practice.collections, ["Quick Resets"])
        XCTAssertEqual(practice.priority, 2)
        XCTAssertEqual(result.bundle.situations.first?.practiceIDs, ["two-minute-reset", "physiological-sigh"])
        let log = try XCTUnwrap(result.bundle.logs.first)
        XCTAssertEqual(log.duration, 20 * 60)
        XCTAssertEqual(log.source, .insightTimer)
        XCTAssertEqual(log.moodAfter, 4)
        let reminder = try XCTUnwrap(result.bundle.reminders.first)
        XCTAssertEqual(reminder.hour, 12)
        XCTAssertEqual(reminder.minute, 30)
        XCTAssertEqual(reminder.weekdays, [2, 3, 4, 5, 6])
    }

    func testSequentialDurationsWithoutStartTimes() throws {
        let csv = """
        type,practice_id,title,kind,duration,text,breath
        practice,evening,Evening Calm,meditation,,Wind down,
        segment,evening,Arrive,speak,1:00,Settle in.,
        segment,evening,Breathe,breathe,3m,,4-7-8
        segment,evening,Rest,rest,90s,,
        """
        let result = MariaCSV.parse(csv)
        XCTAssertTrue(result.errors.isEmpty)
        let p = try XCTUnwrap(result.bundle.practices.first)
        XCTAssertEqual(p.segments.map(\.duration), [60, 180, 90])
        XCTAssertEqual(p.segments[1].breath, .relax478)
    }

    func testGapIsFilledAndUnknownPracticeCreated() throws {
        let csv = """
        type,practice_id,title,kind,start,end,text
        segment,mystery,One,speak,0:00,0:30,Hello.
        segment,mystery,Two,speak,1:00,1:30,Again.
        """
        let result = MariaCSV.parse(csv)
        let p = try XCTUnwrap(result.bundle.practices.first)
        XCTAssertEqual(p.title, "Mystery")
        XCTAssertEqual(p.segments.count, 3)
        XCTAssertEqual(p.segments[1].kind, .rest)
        XCTAssertEqual(p.duration, 90)
        XCTAssertFalse(result.warnings.isEmpty)
    }

    func testMissingHeaderIsAnError() {
        let result = MariaCSV.parse("hello,world\n1,2\n")
        XCTAssertFalse(result.errors.isEmpty)
    }

    func testPracticeWithoutSegmentsGetsDefault() throws {
        let csv = """
        type,practice_id,title,kind,duration,breath
        practice,quick-box,Quick Box,breathing,3:00,4-4-4-4
        """
        let result = MariaCSV.parse(csv)
        let p = try XCTUnwrap(result.bundle.practices.first)
        XCTAssertEqual(p.segments.count, 1)
        XCTAssertEqual(p.segments[0].kind, .breathe)
        XCTAssertEqual(p.segments[0].breath, .box)
        XCTAssertEqual(p.duration, 180)
    }

    func testExportRoundTrip() throws {
        let original = MariaCSV.parse(SeedLibrary.csv).bundle
        let exported = MariaCSV.export(original)
        let reparsed = MariaCSV.parse(exported)
        XCTAssertTrue(reparsed.errors.isEmpty)
        XCTAssertEqual(reparsed.bundle.practices.count, original.practices.count)
        for (a, b) in zip(original.practices, reparsed.bundle.practices) {
            XCTAssertEqual(a.id, b.id)
            XCTAssertEqual(a.title, b.title)
            XCTAssertEqual(a.duration, b.duration)
            XCTAssertEqual(a.segments.map(\.text), b.segments.map(\.text))
            XCTAssertEqual(a.segments.map(\.breath), b.segments.map(\.breath))
            XCTAssertEqual(a.segments.map(\.bell), b.segments.map(\.bell))
            XCTAssertEqual(a.cues.map(\.at), b.cues.map(\.at))
            XCTAssertEqual(a.notes.map(\.text), b.notes.map(\.text))
            XCTAssertEqual(a.tags, b.tags)
            XCTAssertEqual(a.collections, b.collections)
            XCTAssertEqual(a.style, b.style)
            XCTAssertEqual(a.soundscape, b.soundscape)
            XCTAssertEqual(a.palette, b.palette)
        }
        XCTAssertEqual(reparsed.bundle.situations, original.situations)
    }

    func testLogDateFormats() {
        XCTAssertNotNil(MariaCSV.parseDate("2026-11-30T07:15"))
        XCTAssertNotNil(MariaCSV.parseDate("2026-11-30 07:15:00"))
        XCTAssertNotNil(MariaCSV.parseDate("30.11.2026 07:15"))
        XCTAssertNotNil(MariaCSV.parseDate("2026-11-30T07:15:00Z"))
        XCTAssertNil(MariaCSV.parseDate("yesterday"))
    }

    func testAIPromptContainsHeaderAndGoal() {
        let prompt = AIPrompt.make(goal: "A body scan for my lunch break")
        XCTAssertTrue(prompt.contains(MariaCSV.header.joined(separator: ",")))
        XCTAssertTrue(prompt.contains("A body scan for my lunch break"))
        XCTAssertTrue(prompt.contains("two-minute-reset"))
    }
}

final class TimelineTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testEventsForUltraRest() throws {
        let short = try XCTUnwrap(MariaCSV.parse(SeedLibrary.csv).bundle.practices.first { $0.id == "ultra-rest-short" })
        let timeline = Timeline(spec: short)
        XCTAssertEqual(timeline.duration, 495)
        XCTAssertEqual(timeline.starts, [0, 15, 45, 165, 195])
        // Release has a start bell, voice follows after the gap.
        let releaseSpeech = timeline.events.first { event in
            if case .speak(let item) = event.kind { return item.text.hasPrefix("Release") }
            return false
        }
        XCTAssertEqual(releaseSpeech?.time, 15 + Timeline.bellToVoiceGap)
        XCTAssertEqual(timeline.segmentIndex(at: 100), 2)
        XCTAssertEqual(timeline.segmentIndex(at: 300), 4)
        XCTAssertEqual(timeline.nextSegmentStart(after: 100), 165)
        XCTAssertEqual(timeline.previousSegmentStart(before: 100), 45)
        XCTAssertEqual(timeline.previousSegmentStart(before: 46), 15)
        XCTAssertEqual(timeline.events.last?.kind, .end)
        XCTAssertEqual(timeline.speechItems.count, 5 + 5) // 5 segment texts + 5 cues
        // Workout segment speech uses the motivational override.
        let workoutItem = timeline.speechItems.first { $0.text.hasPrefix("Workout") }
        XCTAssertEqual(workoutItem?.style, .motivational)
    }

    func testIntervalBells() throws {
        let timer = try XCTUnwrap(MariaCSV.parse(SeedLibrary.csv).bundle.practices.first { $0.id == "open-awareness-timer" })
        let timeline = Timeline(spec: timer)
        let bells = timeline.events.filter { if case .bell = $0.kind { return true } else { return false } }
        // start + 3 interval bells (5, 10, 15 min) + closing
        XCTAssertEqual(bells.map(\.time), [0, 300, 600, 900, 1200])
    }

    func testBreathLookup() {
        let spec = PracticeSpec(id: "t", title: "T", kind: .breathing, segments: [
            Segment(kind: .speak, title: "Intro", duration: 10, text: "Hi"),
            Segment(kind: .breathe, title: "Box", duration: 64, breath: .box),
        ])
        let timeline = Timeline(spec: spec)
        XCTAssertNil(timeline.breath(at: 5))
        let breath = timeline.breath(at: 15)
        XCTAssertEqual(breath?.pattern, .box)
        XCTAssertEqual(breath?.elapsed ?? 0, 5, accuracy: 0.001)
    }

    func testScaling() {
        let spec = PracticeSpec(id: "t", title: "T", segments: [
            Segment(kind: .speak, title: "A", duration: 60),
            Segment(kind: .rest, title: "B", duration: 120),
        ], cues: [Cue(at: 90, text: "x")])
        let scaled = spec.scaled(to: 360)
        XCTAssertEqual(scaled.duration, 360)
        XCTAssertEqual(scaled.segments.map(\.duration), [120, 240])
        XCTAssertEqual(scaled.cues.first?.at, 180)
    }

    func testValidatorFindsOverrun() {
        let spec = PracticeSpec(id: "t", title: "T", segments: [
            Segment(kind: .speak, title: "Too long", duration: 3, text: "This is a rather long sentence that cannot possibly be spoken in three seconds at all."),
        ])
        XCTAssertFalse(PracticeValidator.warnings(for: spec).isEmpty)
    }
}

final class AudioAndInsightTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testSoundscapesAreBoundedAndAudible() {
        for kind in Soundscape.allCases {
            let generator = SoundscapeGenerator(kind: kind, sampleRate: 22_050, seed: 42)
            let (left, right) = generator.render(frames: 22_050 * 3)
            let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)
            XCTAssertTrue(left.allSatisfy { $0.isFinite } && right.allSatisfy { $0.isFinite }, kind.rawValue)
            XCTAssertLessThanOrEqual(peak, 1.0, kind.rawValue)
            if kind == .silence {
                XCTAssertEqual(peak, 0)
            } else {
                XCTAssertGreaterThan(peak, 0.01, kind.rawValue)
            }
        }
    }

    func testBellsAndWav() {
        for bell in BellSound.allCases {
            let samples = BellSynth.sound(bell, sampleRate: 22_050)
            XCTAssertFalse(samples.isEmpty)
            XCTAssertLessThanOrEqual(samples.map(abs).max() ?? 0, 0.81)
        }
        let wav = WAV.encode([0, 0.5, -0.5, 1], sampleRate: 8000)
        XCTAssertEqual(wav.count, 44 + 8)
        XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
    }

    func testStreaks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = Date(timeIntervalSince1970: 1_800_000_000)
        let days = Set([0, 1, 2, 4].map { calendar.date(byAdding: .day, value: -$0, to: today)! })
        XCTAssertEqual(Insights.currentStreak(days: days, today: today, calendar: calendar), 3)
        XCTAssertEqual(Insights.longestStreak(days: days, calendar: calendar), 3)
        let yesterdayOnly = Set([calendar.date(byAdding: .day, value: -1, to: today)!])
        XCTAssertEqual(Insights.currentStreak(days: yesterdayOnly, today: today, calendar: calendar), 1)
        XCTAssertEqual(Insights.currentStreak(days: [], today: today, calendar: calendar), 0)
    }

    func testFocusCycle() {
        let cycle = FocusCycle()
        XCTAssertEqual(cycle.breakPracticeID(afterBlock: 1), "ultra-rest-short")
        XCTAssertEqual(cycle.breakPracticeID(afterBlock: 2), "ultra-rest-long")
        XCTAssertEqual(cycle.breakPracticeID(afterBlock: 3), "ultra-rest-short")
    }

    func testImportStretchesSegmentsThatCannotHoldTheirSpeech() {
        let long = Array(repeating: "Let the body grow heavy and warm.", count: 6).joined(separator: " ")
        let spec = PracticeSpec(
            id: "fit",
            title: "Fit",
            segments: [
                Segment(kind: .speak, title: "Talk", duration: 10, text: long, style: .calm),
                Segment(kind: .rest, title: "Rest", duration: 60),
            ],
            cues: [Cue(at: 5, text: "Early"), Cue(at: 30, text: "Later")],
            style: .calm
        )
        let fitted = spec.fittedToSpeech(language: .en)
        let spoken = SpeechScript.estimatedDuration(long, style: .calm, language: .en)
        XCTAssertGreaterThanOrEqual(fitted.segments[0].duration, spoken)
        XCTAssertEqual(fitted.segments[0].duration.truncatingRemainder(dividingBy: 5), 0)
        XCTAssertEqual(fitted.segments[1].duration, 60)
        let added = fitted.segments[0].duration - 10
        XCTAssertEqual(fitted.cues[0].at, 5)
        XCTAssertEqual(fitted.cues[1].at, 30 + added)
        // Nothing to do when everything fits.
        let short = PracticeSpec(id: "ok", title: "Ok", segments: [Segment(kind: .speak, title: "Hi", duration: 30, text: "Hello.")])
        XCTAssertEqual(short.fittedToSpeech(language: .en), short)
    }
}
