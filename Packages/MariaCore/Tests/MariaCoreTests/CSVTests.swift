import XCTest
@testable import MariaCore

final class CSVTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testQuotedFieldsAndMultiline() {
        let text = "a,b,c\n1,\"hello, world\",\"line1\nline2\"\n2,\"say \"\"hi\"\"\",x\n"
        let records = CSV.parse(text)
        XCTAssertEqual(records.count, 3)
        XCTAssertEqual(records[1].fields, ["1", "hello, world", "line1\nline2"])
        XCTAssertEqual(records[2].fields, ["2", "say \"hi\"", "x"])
        XCTAssertEqual(records[2].line, 4)
    }

    func testSemicolonDelimiterDetection() {
        let text = "type;practice_id;title\npractice;a;Hello, there\n"
        XCTAssertEqual(CSV.detectDelimiter(text), ";")
        let records = CSV.parse(text)
        XCTAssertEqual(records[1].fields, ["practice", "a", "Hello, there"])
    }

    func testStripsCodeFencesAndChatter() {
        let text = "Sure! Here is your file:\n```csv\ntype,title\npractice,Hi\n```\nEnjoy!"
        let records = CSV.parse(text)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0].fields, ["type", "title"])
    }

    func testCRLFAndBOM() {
        let text = "\u{FEFF}a,b\r\n1,2\r\n"
        let records = CSV.parse(text)
        XCTAssertEqual(records.map(\.fields), [["a", "b"], ["1", "2"]])
    }

    func testSerializeRoundTrip() {
        let rows = [["a", "b, c", "d\"e"], ["multi\nline", "", " x "]]
        let text = CSV.serialize(rows)
        XCTAssertEqual(CSV.parse(text).map(\.fields), rows)
    }
}

final class TimeCodeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testParse() {
        XCTAssertEqual(TimeCode.parse("0:30"), 30)
        XCTAssertEqual(TimeCode.parse("2:30"), 150)
        XCTAssertEqual(TimeCode.parse("16:00"), 960)
        XCTAssertEqual(TimeCode.parse("1:02:03"), 3723)
        XCTAssertEqual(TimeCode.parse("90"), 90)
        XCTAssertEqual(TimeCode.parse("90s"), 90)
        XCTAssertEqual(TimeCode.parse("1.5m"), 90)
        XCTAssertEqual(TimeCode.parse("2 min"), 120)
        XCTAssertEqual(TimeCode.parse("1m30s"), 90)
        XCTAssertEqual(TimeCode.parse("1 h 10 min"), 4200)
        XCTAssertNil(TimeCode.parse(""))
        XCTAssertNil(TimeCode.parse("soon"))
    }

    func testFormat() {
        XCTAssertEqual(TimeCode.clock(30), "0:30")
        XCTAssertEqual(TimeCode.clock(495), "8:15")
        XCTAssertEqual(TimeCode.clock(3723), "1:02:03")
        XCTAssertEqual(TimeCode.short(45), "45 s")
        XCTAssertEqual(TimeCode.short(480), "8 min")
        XCTAssertEqual(TimeCode.short(495), "8 min 15 s")
        XCTAssertEqual(TimeCode.short(4200), "1 h 10 min")
    }
}

final class BreathPatternTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testParseNotations() {
        XCTAssertEqual(BreathPattern(string: "4-7-8"), BreathPattern(inhale: 4, holdIn: 7, exhale: 8))
        XCTAssertEqual(BreathPattern(string: "4-4-4-4"), .box)
        XCTAssertEqual(BreathPattern(string: "5.5-5.5"), .coherent)
        XCTAssertEqual(BreathPattern(string: "2+1-0-6"), .sigh)
        XCTAssertEqual(BreathPattern(string: "in 4 hold 7 out 8"), BreathPattern(inhale: 4, holdIn: 7, exhale: 8))
        XCTAssertEqual(BreathPattern(string: "4/0/6/0"), .longExhale)
        XCTAssertNil(BreathPattern(string: "abc"))
        XCTAssertNil(BreathPattern(string: "0-0-0"))
    }

    func testNotationRoundTrip() {
        for preset in BreathPattern.presets {
            XCTAssertEqual(BreathPattern(string: preset.pattern.notation), preset.pattern, preset.name)
        }
    }

    func testPhases() {
        let p = BreathPattern.relax478
        XCTAssertEqual(p.cycleDuration, 19)
        XCTAssertEqual(p.state(at: 0).phase, .inhale)
        XCTAssertEqual(p.state(at: 5).phase, .holdIn)
        XCTAssertEqual(p.state(at: 12).phase, .exhale)
        XCTAssertEqual(p.state(at: 19.5).phase, .inhale)
        XCTAssertEqual(p.state(at: 19.5).cycle, 1)
        XCTAssertEqual(p.state(at: 4).orbScale, 1.0, accuracy: 0.01)
        XCTAssertEqual(p.state(at: 0).orbScale, BreathPattern.minScale, accuracy: 0.01)
        let sigh = BreathPattern.sigh
        XCTAssertEqual(sigh.state(at: 2.5).phase, .topUp)
    }
}

final class SpeechScriptTests: XCTestCase {
    func testPauseMarkup() {
        let pieces = SpeechScript.pieces("Breathe in. [pause 2s] And out. [pause] [breath] Rest.")
        XCTAssertEqual(pieces, [.text("Breathe in."), .pause(2), .text("And out."), .pause(4.5), .text("Rest.")])
        XCTAssertEqual(SpeechScript.plainText("Hello [pause 2s] there"), "Hello there")
        XCTAssertEqual(SpeechScript.elevenLabsText("A [pause 5s] B"), "A <break time=\"3.0s\" /> <break time=\"2.0s\" /> B")
    }

    func testUnknownBracketsStayText() {
        XCTAssertEqual(SpeechScript.plainText("Say [name] now"), "Say [name] now")
    }

    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testEstimate() {
        let text = "Let the breath come and go on its own, softly and slowly now."
        let estimate = SpeechScript.estimatedDuration(text, style: .neutral, language: .en)
        XCTAssertEqual(estimate, 13 * 60 / 150 + 0.35, accuracy: 0.01)
        let german = SpeechScript.estimatedDuration(text, style: .neutral, language: .de)
        XCTAssertGreaterThan(german, estimate)
    }

    func testCountMarkers() {
        XCTAssertEqual(SpeechScript.pieces("[count 3]"), [.beats(["One", "Two", "Three"], interval: 1)])
        XCTAssertEqual(SpeechScript.pieces("[countdown 3]"), [.beats(["Three", "Two", "One"], interval: 1)])
        XCTAssertEqual(SpeechScript.pieces("[count 2 every 6s]"), [.beats(["One", "Two"], interval: 6)])
        XCTAssertEqual(SpeechScript.pieces("[count 4 to 2]"), [.beats(["Four", "Three", "Two"], interval: 1)])
        AppLanguage.chosen = .de
        XCTAssertEqual(SpeechScript.pieces("[zählen 3 alle 2s]"), [.beats(["Eins", "Zwei", "Drei"], interval: 2)])
        XCTAssertEqual(AppLanguage.de.numberWord(21), "einundzwanzig")
        XCTAssertEqual(AppLanguage.de.numberWord(30), "dreißig")
        XCTAssertEqual(AppLanguage.en.numberWord(42), "forty-two")
    }

    func testWrittenCountsFollowTheBeat() {
        let pieces = SpeechScript.pieces("Count with me. One… two… three… four. Then rest.")
        XCTAssertEqual(pieces, [.text("Count with me."), .beats(["One", "two", "three", "four"], interval: 1), .text("Then rest.")])
        // Two numbers are just text.
        XCTAssertEqual(SpeechScript.pieces("One… two… up to ten."), [.text("One… two… up to ten.")])
        XCTAssertEqual(SpeechScript.pieces("Eins, zwei, drei."), [.beats(["Eins", "zwei", "drei"], interval: 1)])
        XCTAssertEqual(SpeechScript.estimatedDuration("[count 10]", style: .calm, language: .en), 10, accuracy: 0.01)
    }

    func testSentencesAndSteps() {
        XCTAssertEqual(SpeechScript.sentences("Breathe in. Hold it! Ja. Gut? Zum Beispiel z. B. so."),
                       ["Breathe in.", "Hold it!", "Ja.", "Gut?", "Zum Beispiel z. B. so."])
        XCTAssertEqual(SpeechScript.sentences("Talk to Dr. Lee. Then e.g. rest."), ["Talk to Dr. Lee.", "Then e.g. rest."])
        let steps = SpeechScript.steps("Sit down. Close your eyes. [pause 2s] [count 2]", style: .meditative)
        XCTAssertEqual(steps, [
            SpeechStep(text: "Sit down.", gapAfter: VoiceStyle.meditative.sentenceGap),
            SpeechStep(text: "Close your eyes."),
            SpeechStep(text: nil, minimum: 2),
            SpeechStep(text: "One", minimum: 1),
            SpeechStep(text: "Two", minimum: 1),
        ])
        // Motivational speaks in one go.
        XCTAssertEqual(SpeechScript.steps("Go. Now.", style: .motivational), [SpeechStep(text: "Go. Now.")])
        XCTAssertEqual(SpeechScript.clipTexts("One. [count 1] One.", style: .calm), ["One.", "One"])
    }

    func testFingerprintStable() {
        XCTAssertEqual(Fingerprint.hex("abc"), Fingerprint.hex("abc"))
        XCTAssertNotEqual(Fingerprint.hex("abc"), Fingerprint.hex("abd"))
        XCTAssertNotEqual(Fingerprint.hex("a", "bc"), Fingerprint.hex("ab", "c"))
        XCTAssertEqual(Fingerprint.hex("").count, 16)
    }
}

final class VocabularyTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testLenientParsing() {
        XCTAssertEqual(PracticeKind.parse("Break"), .breakProtocol)
        XCTAssertEqual(PracticeKind.parse("body scan"), .bodyScan)
        XCTAssertEqual(PracticeKind.parse("Ultra-Rest"), .breakProtocol)
        XCTAssertEqual(SegmentKind.parse("Workout"), .activity)
        XCTAssertEqual(SegmentKind.parse("do nothing"), .rest)
        XCTAssertEqual(VoiceStyle.parse("Motivating"), .motivational)
        XCTAssertEqual(Soundscape.parse("none"), .silence)
        XCTAssertEqual(Soundscape.parse("brown noise"), .brownNoise)
        XCTAssertEqual(Palette.parse("teal"), .stillwater)
        XCTAssertEqual(LogSource.parse("Insight Timer"), .insightTimer)
        XCTAssertEqual("Ultra-Rest · Short Break".slug, "ultra-rest-short-break")
    }

    func testBellPlan() {
        let plan = BellPlan(string: "start;every 5m")
        XCTAssertTrue(plan.atStart)
        XCTAssertFalse(plan.atEnd)
        XCTAssertEqual(plan.interval, 300)
        XCTAssertEqual(BellPlan(string: plan.notation), plan)
        XCTAssertTrue(BellPlan(string: "both").atEnd)
    }

    func testWeekdays() {
        XCTAssertEqual(ReminderSpec.parseWeekdays("weekdays"), [2, 3, 4, 5, 6])
        XCTAssertEqual(ReminderSpec.parseWeekdays("mon;wed;fri"), [2, 4, 6])
        XCTAssertEqual(ReminderSpec.parseWeekdays("daily"), [])
    }
}
