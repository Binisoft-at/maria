import XCTest
@testable import MariaCore

final class BreathingOptionsTests: XCTestCase {
    private let seed = MariaCSV.parse(SeedLibrary.csv).bundle.practices

    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    private func practice(_ id: String) -> PracticeSpec {
        guard let spec = seed.first(where: { $0.id == id }) else {
            XCTFail("\(id) missing from the seed")
            return PracticeSpec(id: id, title: id)
        }
        return spec
    }

    func testStandardOptionsChangeNothing() {
        let spec = practice("relax-478")
        XCTAssertEqual(spec.applying(.standard), spec)
        XCTAssertEqual(spec.applying(BreathingOptions(cycles: [0])), spec)
    }

    func testQuick478IsShortIntroThenBreathing() {
        let spec = practice("relax-478")
        XCTAssertTrue(spec.isBreathingFocused)
        var options = BreathingOptions(mode: .quick)
        options.setCycles(4, at: 0)
        let quick = spec.applying(options)

        XCTAssertEqual(quick.segments.count, 2, "intro + breathing, no outro")
        let intro = quick.segments[0]
        XCTAssertEqual(intro.kind, .speak)
        XCTAssertTrue(intro.bell.atStart)
        XCTAssertEqual(intro.text, "In for four, hold for seven, out for eight. Follow the circle.")
        XCTAssertLessThanOrEqual(intro.duration, 15, "the quick intro stays short")
        let spoken = SpeechScript.estimatedDuration(intro.text, style: quick.style)
        XCTAssertGreaterThan(intro.duration, spoken + Timeline.bellToVoiceGap, "the intro text fits")

        let breathe = quick.segments[1]
        XCTAssertEqual(breathe.kind, .breathe)
        XCTAssertEqual(breathe.breath, .relax478)
        XCTAssertEqual(breathe.duration, 4 * 19, accuracy: 0.01)
        XCTAssertTrue(breathe.text.isEmpty, "no second explanation")
        XCTAssertFalse(breathe.bell.atStart)
        XCTAssertEqual(quick.duration, intro.duration + 76, accuracy: 0.01)

        // The timeline ends right after the breathing: closing bowl, nothing spoken afterwards.
        let timeline = Timeline(spec: quick)
        let lastSpeech = timeline.events.last { if case .speak = $0.kind { return true } else { return false } }
        XCTAssertLessThan(lastSpeech?.time ?? 0, intro.duration)
    }

    func testQuickIntroKeepsAStableIdentity() {
        let spec = practice("box-breathing")
        let a = spec.applying(BreathingOptions(mode: .quick))
        let b = spec.applying(BreathingOptions(mode: .quick))
        XCTAssertEqual(a.segments.map(\.id), b.segments.map(\.id))
        XCTAssertEqual(a.segments[0].text, "In for four, hold for four, out for four, hold for four. Follow the circle.")
    }

    func testGuidedWithOwnCyclesKeepsIntroAndOutro() {
        let spec = practice("relax-478")
        var options = BreathingOptions()
        options.setCycles(8, at: 0)
        let custom = spec.applying(options)
        XCTAssertEqual(custom.segments.count, spec.segments.count)
        XCTAssertEqual(custom.segments.map(\.title), spec.segments.map(\.title))
        XCTAssertEqual(custom.segments[1].duration, 8 * 19, accuracy: 0.01)
        XCTAssertEqual(custom.segments[0].duration, spec.segments[0].duration)
        XCTAssertEqual(custom.segments[2].duration, spec.segments[2].duration)
    }

    func testWrittenCyclesAreWholeCycles() {
        let spec = practice("relax-478")
        let index = spec.breathingSegmentIndices[0]
        XCTAssertEqual(spec.writtenCycles(ofSegment: index), Int(spec.segments[index].duration / 19))
        XCTAssertGreaterThanOrEqual(practice("micro-break").writtenCycles(ofSegment: 1), 1)
    }

    func testQuickModeOnlyForBreathingPractices() {
        let spec = practice("overwhelm-calm")
        XCTAssertTrue(spec.hasBreathing)
        XCTAssertFalse(spec.isBreathingFocused)
        let applied = spec.applying(BreathingOptions(mode: .quick))
        XCTAssertEqual(applied, spec, "a practice built around talking keeps its parts")
    }

    func testCuesMoveWithTheirSegment() {
        let spec = PracticeSpec(
            id: "t",
            title: "T",
            kind: .breathing,
            segments: [
                Segment(kind: .speak, title: "Intro", duration: 30, text: "Hello."),
                Segment(kind: .breathe, title: "Breathe", duration: 110, breath: .coherent),
                Segment(kind: .rest, title: "Rest", duration: 30, text: "Rest."),
            ],
            cues: [Cue(at: 10, text: "in intro"), Cue(at: 60, text: "in breathing"), Cue(at: 130, text: "late"), Cue(at: 150, text: "in rest")]
        )
        var options = BreathingOptions(mode: .quick)
        options.setCycles(5, at: 0) // 55 s
        let quick = spec.applying(options)
        let introLength = quick.segments[0].duration
        XCTAssertEqual(quick.cues.map(\.text), ["in breathing"], "intro and rest are gone, the late cue no longer fits")
        XCTAssertEqual(quick.cues.first?.at ?? 0, introLength + 30, accuracy: 0.01)

        var guided = BreathingOptions()
        guided.setCycles(20, at: 0) // 220 s
        let longer = spec.applying(guided)
        XCTAssertEqual(longer.cues.map(\.at), [10, 60, 130, 260] as [TimeInterval], "the rest cue moves 110 s later")
    }

    func testSetCyclesTrimsTrailingDefaults() {
        var options = BreathingOptions()
        options.setCycles(6, at: 2)
        XCTAssertEqual(options.cycles, [0, 0, 6])
        XCTAssertEqual(options.cycles(at: 2), 6)
        XCTAssertNil(options.cycles(at: 0))
        options.setCycles(nil, at: 2)
        XCTAssertEqual(options.cycles, [])
        XCTAssertTrue(options.isStandard)
    }

    func testSpokenNumbers() {
        XCTAssertEqual(BreathingOptions.spokenNumber(4), "four")
        XCTAssertEqual(BreathingOptions.spokenNumber(5.5), "five and a half")
        XCTAssertEqual(BreathingOptions.introText(for: .coherent), "In for five and a half, out for five and a half. Follow the circle.")
        XCTAssertTrue(BreathingOptions.introText(for: .sigh).contains("sip in"))
    }

    func testSimpleBreathingPractice() {
        let quick = PracticeSpec.breathing(.relax478, name: "4-7-8", cycles: 4, quick: true)
        XCTAssertEqual(quick.segments.map(\.kind), [.speak, .breathe])
        XCTAssertEqual(quick.segments[1].duration, 76, accuracy: 0.01)
        let guided = PracticeSpec.breathing(.box, name: "Box", cycles: 3, quick: false)
        XCTAssertEqual(guided.segments.map(\.kind), [.speak, .breathe, .rest])
        XCTAssertEqual(guided.duration, 10 + 48 + 10, accuracy: 0.01)
        XCTAssertNotEqual(quick.id, PracticeSpec.breathing(.relax478, name: "4-7-8", cycles: 4, quick: false).id)
        XCTAssertEqual(BreathPattern.relax478.suggestedCycles, 4)
    }

    // MARK: Voice setup

    func testVoiceSetupFollowsThePhoneRules() {
        let setup = VoiceSetup(primaryVoiceID: "dallin", alternateVoiceID: "sara", modelID: "m", usesElevenLabs: true, defaultChoice: .primary)
        XCTAssertEqual(setup.voiceID(forPracticeVoice: ""), "dallin")
        XCTAssertEqual(setup.voiceID(forPracticeVoice: "female"), "sara")
        XCTAssertEqual(setup.voiceID(forPracticeVoice: "apple"), nil)
        XCTAssertEqual(setup.voiceID(forPracticeVoice: "abc123"), "abc123")

        var alt = setup
        alt.defaultChoice = .alternate
        XCTAssertEqual(alt.voiceID(forPracticeVoice: ""), "sara")
        XCTAssertEqual(alt.voiceID(forPracticeVoice: "male"), "dallin")

        var off = setup
        off.usesElevenLabs = false
        XCTAssertNil(off.voiceID(forPracticeVoice: "abc123"))

        XCTAssertEqual(setup.clipFileName(text: "Breathe in", style: .calm, voiceID: "dallin"), Fingerprint.voiceClip(text: "Breathe in", voiceID: "dallin", modelID: "m", style: .calm) + ".mp3")
        XCTAssertEqual(WatchPhrases.items.count, BreathPhase.allCases.count * 2)
        XCTAssertEqual(VoiceSetup.breathCue(.inhale, practiceStyle: .motivational).style, .neutral)
        XCTAssertEqual(VoiceSetup.breathCue(.exhale, practiceStyle: .sleepy).style, .calm)

        let decoded = try? JSONDecoder().decode(VoiceSetup.self, from: JSONEncoder().encode(setup))
        XCTAssertEqual(decoded, setup)
    }

    func testFavoriteBreathingIsMostUsedInTwoWeeks() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        let uses = [
            BreathingFavorite.Use(pattern: .box, date: now.addingTimeInterval(-3600)),
            BreathingFavorite.Use(pattern: .coherent, date: now.addingTimeInterval(-7200)),
            BreathingFavorite.Use(pattern: .coherent, date: now.addingTimeInterval(-3 * day)),
            BreathingFavorite.Use(pattern: .box, date: now.addingTimeInterval(-20 * day)),
            BreathingFavorite.Use(pattern: .box, date: now.addingTimeInterval(-21 * day)),
        ]
        XCTAssertEqual(BreathingFavorite.favorite(from: uses, now: now)?.id, "coherent")
        XCTAssertNil(BreathingFavorite.favorite(from: [], now: now))
        // A tie goes to the most recent one.
        let tie = [
            BreathingFavorite.Use(pattern: .coherent, date: now.addingTimeInterval(-2 * day)),
            BreathingFavorite.Use(pattern: .relax478, date: now.addingTimeInterval(-1 * day)),
        ]
        XCTAssertEqual(BreathingFavorite.favorite(from: tie, now: now)?.id, "478")
        XCTAssertEqual(BreathingFavorite.pattern(forPracticeID: "breathe-4-4-4-4-6-quick", library: [])?.notation, BreathPattern.box.notation)
        XCTAssertEqual(BreathingFavorite.pattern(forPracticeID: "breathe-4-0-6-0-5", library: [])?.notation, BreathPattern.longExhale.notation)
    }
}
