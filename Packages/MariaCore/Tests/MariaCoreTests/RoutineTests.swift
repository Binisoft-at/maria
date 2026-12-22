import XCTest
@testable import MariaCore

final class RoutineTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    // MARK: Model

    func testMorningRoutineDefaults() throws {
        let routine = Routine.morning
        XCTAssertEqual(routine.steps.map(\.id), ["water", "cold-shower", "teeth", "plank", "breathing", "prayer", "incantations"])
        XCTAssertEqual(routine.displayTitle, "Morning routine")
        XCTAssertEqual(routine.logID, "routine.morning")
        let cold = try XCTUnwrap(routine.steps.first { $0.id == "cold-shower" })
        XCTAssertEqual(cold.kind, .timer)
        XCTAssertEqual(cold.effect, .cold)
        XCTAssertEqual(cold.seconds, 120, "2 minutes by default")
        XCTAssertEqual(cold.quickSeconds, [60, 120])
        XCTAssertTrue(cold.autoFinish)
        XCTAssertTrue(cold.waterLock)
        let plank = try XCTUnwrap(routine.steps.first { $0.id == "plank" })
        XCTAssertEqual(plank.kind, .challenge)
        XCTAssertEqual(plank.seconds, 300)
        let breathing = try XCTUnwrap(routine.steps.first { $0.id == "breathing" })
        XCTAssertEqual(breathing.breathing.rounds, 3)
        XCTAssertEqual(breathing.breathing.breaths, 30)
        XCTAssertTrue(routine.steps.first { $0.id == "prayer" }?.isEmpty ?? false, "no prayer text until you add it")
        // Nothing to play yet: prayer and incantations wait switched off, so a first run never meets an empty step.
        XCTAssertEqual(routine.activeSteps.map(\.id), ["water", "cold-shower", "teeth", "plank", "breathing"])
        XCTAssertFalse(routine.steps.first { $0.id == "prayer" }?.isEnabled ?? true)
        XCTAssertFalse(routine.steps.first { $0.id == "incantations" }?.isEnabled ?? true)
        XCTAssertTrue(routine.stepsNeedingContent.isEmpty)
        var switchedOn = routine
        for i in switchedOn.steps.indices { switchedOn.steps[i].isEnabled = true }
        XCTAssertEqual(switchedOn.stepsNeedingContent.map(\.id), ["prayer", "incantations"], "switched on but still empty")
        XCTAssertGreaterThan(routine.estimatedSeconds, 15 * 60)
        XCTAssertEqual(cold.displayTitle, "Cold shower")
        AppLanguage.chosen = .de
        XCTAssertEqual(cold.displayTitle, "Kalt duschen", "built-in names follow the language")
        XCTAssertEqual(Routine.morning.displayTitle, "Morgenroutine")
    }

    func testRoundTripAndLenientDecoding() throws {
        var routine = Routine.morning
        routine.steps[0].title = "Big glass"
        routine.steps[4].breathing.secondsPerBreath = 2.5
        routine.reminder = RoutineReminder(isEnabled: true, hour: 5, minute: 45, weekdays: [2, 3, 4, 5, 6])
        let data = try XCTUnwrap(routine.encoded())
        XCTAssertEqual(Routine.decode(data), routine)
        XCTAssertEqual(routine.encoded(), Routine.decode(data)?.encoded(), "stable encoding")

        // Older or newer versions: missing fields take defaults, unknown values don't break the routine.
        let sparse = #"{"steps":[{"id":"x","kind":"timer","seconds":90},{"id":"y","kind":"teleport","future":true}]}"#
        let decoded = try XCTUnwrap(Routine.decode(Data(sparse.utf8)))
        XCTAssertEqual(decoded.id, Routine.morningID)
        XCTAssertEqual(decoded.steps.count, 2)
        XCTAssertEqual(decoded.steps[0].seconds, 90)
        XCTAssertEqual(decoded.steps[0].cueEvery, 30)
        XCTAssertEqual(decoded.steps[0].symbol, "timer")
        XCTAssertEqual(decoded.steps[1].kind, .check)
        XCTAssertTrue(decoded.voice)
        XCTAssertFalse(decoded.reminder.isEnabled)
    }

    // MARK: Timer and challenge

    func testColdShowerCues() {
        let cues = RoutineCues.timer(target: 120, every: 30, autoFinish: true)
        let spoken = cues.filter { $0.text != nil }.map { "\(Int($0.at)) \($0.text!)" }
        XCTAssertEqual(spoken, ["30 30 seconds", "60 Halfway", "90 30 seconds left", "120 Done!"])
        XCTAssertEqual(cues.filter { $0.haptic == .tick }.map(\.at), [117, 118, 119])
        XCTAssertTrue(cues.last?.finishes ?? false, "ends itself – hands are wet")

        let short = RoutineCues.timer(target: 60, every: 30, autoFinish: true)
        XCTAssertEqual(short.compactMap(\.text), ["30 seconds left", "Done!"])

        let open = RoutineCues.timer(target: 60, every: 30, autoFinish: false, limit: 120)
        XCTAssertFalse(open.contains { $0.finishes })
        XCTAssertEqual(open.filter { $0.at > 60 }.compactMap(\.text), ["1 minute 30", "2 minutes"])

        AppLanguage.chosen = .de
        XCTAssertEqual(RoutineCues.timer(target: 120, every: 30, autoFinish: true).compactMap(\.text),
                       ["30 Sekunden", "Halbzeit", "Noch 30 Sekunden", "Geschafft!"])
    }

    func testPlankRunsIntoOvertime() {
        let cues = RoutineCues.challenge(target: 300, every: 30, limit: 390)
        let text = Dictionary(uniqueKeysWithValues: cues.compactMap { cue in cue.text.map { (Int(cue.at), $0) } })
        XCTAssertEqual(text[60], "1 minute")
        XCTAssertEqual(text[150], "Halfway")
        XCTAssertEqual(text[270], "30 seconds left")
        XCTAssertEqual(text[300], "Goal reached! Keep going if you can.")
        XCTAssertEqual(text[330], "5 minutes 30 – strong!")
        XCTAssertEqual(text[360], "6 minutes – you’re on fire!")
        XCTAssertFalse(cues.contains { $0.finishes }, "a challenge never stops by itself")
        XCTAssertTrue(cues.filter { $0.at > 300 }.allSatisfy { $0.haptic == .fire })
    }

    func testChallengeLookChangesInSteps() {
        let start = ChallengeStage.at(0, target: 300)
        XCTAssertEqual(start.stage, 0)
        XCTAssertLessThan(start.primary.saturation, 0.1, "greyish at the start")
        XCTAssertEqual(start.headline, "Settle in")
        XCTAssertEqual(ChallengeStage.at(9, target: 300), start, "nothing changes within 10 seconds")
        let ten = ChallengeStage.at(10, target: 300)
        XCTAssertGreaterThan(ten.primary.brightness, start.primary.brightness, "a touch brighter every 10 s")
        XCTAssertEqual(ten.stage, 0)
        XCTAssertGreaterThan(ChallengeStage.at(30, target: 300).primary.saturation, start.primary.saturation, "more colour every 30 s")
        XCTAssertEqual(ChallengeStage.at(65, target: 300).stage, 1, "a new look every minute of five")
        XCTAssertEqual(ChallengeStage.at(150, target: 300).heat, 0.5, accuracy: 0.001)
        let past = ChallengeStage.at(310, target: 300)
        XCTAssertTrue(past.isOvertime)
        XCTAssertEqual(past.stage, 5)
        XCTAssertGreaterThan(past.fire, 0)
        XCTAssertEqual(past.headline, "On fire!")
        XCTAssertEqual(ChallengeStage.at(300 + 400, target: 300).fire, 1)
        XCTAssertEqual(ChallengeStage.at(300 + 130, target: 300).headline, "Legendary")
    }

    // MARK: Wim Hof

    func testWimHofRounds() throws {
        let plan = WimHofPlan(WimHofOptions())
        XCTAssertEqual(plan.blocks.count, 9)
        XCTAssertEqual(plan.blocks[0], .breaths(round: 1))
        XCTAssertEqual(plan.blocks[1], .retention(round: 1))
        XCTAssertEqual(plan.blocks[2], .recovery(round: 1))
        XCTAssertEqual(plan.duration(of: .breaths(round: 1)), 93, "3 s lead-in + 30 × 3 s")
        XCTAssertNil(plan.duration(of: .retention(round: 1)), "hold until you tap")
        XCTAssertEqual(plan.duration(of: .recovery(round: 1)), 20)

        XCTAssertNil(plan.breath(at: 1), "lead-in")
        let first = try XCTUnwrap(plan.breath(at: 3.1))
        XCTAssertEqual(first.number, 1)
        XCTAssertEqual(first.phase, .inhale)
        XCTAssertEqual(try XCTUnwrap(plan.breath(at: 3 + 1.65 + 0.1)).phase, .exhale)
        XCTAssertEqual(try XCTUnwrap(plan.breath(at: 3 + 29 * 3 + 0.5)).number, 30)
        XCTAssertNil(plan.breath(at: 93.1))

        let cues = plan.cues(for: .breaths(round: 2))
        XCTAssertEqual(cues.first?.text, "Round 2")
        let texts = cues.compactMap(\.text)
        XCTAssertEqual(texts[1], "Inhale")
        XCTAssertEqual(texts[2], "Exhale")
        XCTAssertTrue(texts.contains("10"))
        XCTAssertEqual(texts.suffix(2), ["Last one", "Breathe out – and hold"])
        XCTAssertEqual(cues.count, 1 + 60)
        XCTAssertEqual(plan.cues(for: .retention(round: 1)).first?.text, "30 seconds")
        XCTAssertEqual(plan.cues(for: .recovery(round: 1)).last?.at, 17.5)

        let fast = WimHofPlan(WimHofOptions(rounds: 2, breaths: 20, secondsPerBreath: 2, retention: false))
        XCTAssertEqual(fast.blocks, [.breaths(round: 1), .rest(round: 1), .breaths(round: 2)])
        XCTAssertEqual(fast.cues(for: .breaths(round: 1)).compactMap(\.text).prefix(3), ["Round 1", "In", "Out"])
        XCTAssertEqual(fast.cues(for: .breaths(round: 1)).compactMap(\.text).last, "Out", "no hold without retention")
        XCTAssertTrue(plan.phrases.contains("Breathe in deeply – and hold"))
    }

    // MARK: Clock, speech, prayer

    func testClockPauses() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var clock = RoutineClock()
        clock.start(t0)
        XCTAssertEqual(clock.elapsed(t0.addingTimeInterval(10)), 10)
        clock.pause(t0.addingTimeInterval(10))
        XCTAssertEqual(clock.elapsed(t0.addingTimeInterval(100)), 10, "paused")
        clock.start(t0.addingTimeInterval(100))
        XCTAssertEqual(clock.elapsed(t0.addingTimeInterval(105)), 15)
        XCTAssertTrue(clock.isRunning)
    }

    func testSpokenDurations() {
        XCTAssertEqual(RoutineSpeech.duration(30), "30 seconds")
        XCTAssertEqual(RoutineSpeech.duration(60), "1 minute")
        XCTAssertEqual(RoutineSpeech.duration(90), "1 minute 30")
        XCTAssertEqual(RoutineSpeech.duration(150), "2 minutes 30")
        AppLanguage.chosen = .de
        XCTAssertEqual(RoutineSpeech.remaining(30), "Noch 30 Sekunden")
        XCTAssertEqual(RoutineSpeech.duration(90), "1 Minute 30")
        XCTAssertEqual(RoutineSpeech.duration(300), "5 Minuten")
    }

    func testPrayerTextBecomesParts() {
        let text = """
        [Standing]
        # Opening
        First line of the opening
        second line

        Another part with five words

        [Bowing]
        Words while bowing
        """
        let parts = PrayerText.parts(from: text)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts[0].title, "Opening")
        XCTAssertEqual(parts[0].posture, "Standing")
        XCTAssertEqual(parts[0].text, "First line of the opening\nsecond line")
        XCTAssertEqual(parts[1].posture, "Standing", "the position stays until the next one")
        XCTAssertEqual(parts[2].posture, "Bowing")
        XCTAssertTrue(parts.allSatisfy(\.spoken))
        XCTAssertEqual(PrayerText.estimatedSeconds("one two three four five six"), 5)
        XCTAssertEqual(parts[1].seconds, PrayerText.estimatedSeconds("Another part with five words"))
    }

    func testPrayerRepeatsAndDurations() {
        let text = """
        [Bowing]
        # Bow (12 s)
        3× Small before you

        # Rise
        3x: Thanks for the day
        """
        let parts = PrayerText.parts(from: text)
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0].title, "Bow")
        XCTAssertEqual(parts[0].seconds, 12, "a duration in the title wins")
        XCTAssertTrue(parts[0].hasOwnTime, "12 s is more than the 9 s reading takes")
        XCTAssertTrue(PrayerText.parts(from: "# Preparation (40 s)\nBreathe three times").first?.hasOwnTime ?? false)
        XCTAssertFalse(parts[1].hasOwnTime)
        XCTAssertEqual(parts[0].repeats, 3)
        XCTAssertEqual(parts[0].text, "Small before you")
        XCTAssertEqual(parts[0].spokenText, "Small before you\n\nSmall before you\n\nSmall before you")
        XCTAssertEqual(parts[1].repeats, 3)
        XCTAssertEqual(parts[1].text, "Thanks for the day")
        XCTAssertEqual(parts[1].seconds, PrayerText.estimatedSeconds("Thanks for the day", repeats: 3))
        XCTAssertGreaterThan(PrayerText.estimatedSeconds("one two three four", repeats: 3), PrayerText.estimatedSeconds("one two three four"))
        XCTAssertEqual(PrayerText.parts(from: "2. Prostration\nWords").first?.repeats, 1, "a numbered title is no repeat")
        XCTAssertEqual(PrayerText.parts(from: "10 breaths in silence").first?.text, "10 breaths in silence")
        XCTAssertEqual(PrayerText.parts(from: "# Standing (still)\nWords").first?.title, "Standing (still)")

        // Stored before repeats existed: still once.
        let old = Data(#"{"id":"a","text":"Old words","posture":"Standing"}"#.utf8)
        let decoded = try? JSONDecoder().decode(PrayerPart.self, from: old)
        XCTAssertEqual(decoded?.repeats, 1)
        XCTAssertEqual(decoded?.spokenText, "Old words")
        XCTAssertEqual(RoutinePhrases.prayerItem(parts[0]).text, parts[0].spokenText)
    }

    func testSeveralPrayersInOneText() {
        let text = """
        == First prayer ==
        > Dawn · 2 cycles

        [Standing]
        # Opening
        Words of the opening

        3× Short words

        == Second prayer ==
        Only one part
        """
        let prayers = PrayerText.prayers(from: text)
        XCTAssertEqual(prayers.map(\.title), ["First prayer", "Second prayer"])
        XCTAssertEqual(prayers[0].note, "Dawn · 2 cycles")
        XCTAssertEqual(prayers[0].parts.count, 2)
        XCTAssertEqual(prayers[0].parts[1].repeats, 3)
        XCTAssertEqual(prayers[0].parts[1].posture, "Standing")
        XCTAssertEqual(prayers[1].parts.map(\.text), ["Only one part"])
        XCTAssertEqual(prayers[1].parts[0].posture, "", "each prayer starts without a position")

        let single = PrayerText.prayers(from: "Just a text\n\nIn two parts")
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0].title, "")
        XCTAssertEqual(single[0].parts.count, 2)
        XCTAssertTrue(PrayerText.prayers(from: "  \n").isEmpty)
    }

    func testPrayerListAndLinkedStep() throws {
        let parts = [PrayerPart(id: "p1", text: "Words", spoken: false), PrayerPart(id: "p2", text: "More words")]
        let prayer = Routine.prayer(id: "prayer-a", title: "Dawn prayer", note: "At dawn", parts: parts, mode: .text)
        XCTAssertTrue(prayer.isPrayer)
        XCTAssertEqual(prayer.logKind, .prayer)
        XCTAssertEqual(prayer.logID, "routine.prayer-a")
        XCTAssertEqual(prayer.displayTitle, "Dawn prayer")
        XCTAssertEqual(prayer.prayerStep?.displayTitle, "Dawn prayer")
        XCTAssertFalse(Routine.morning.isPrayer)
        XCTAssertEqual(Routine.morning.logKind, .routine)

        var morning = Routine.morning
        let index = try XCTUnwrap(morning.steps.firstIndex { $0.kind == .prayer })
        morning.steps[index].prayer.source = "prayer-a"
        XCTAssertTrue(morning.steps[index].isEmpty, "unresolved, the link alone has no text")
        let resolved = morning.resolvingPrayers([prayer])
        XCTAssertEqual(resolved.steps[index].prayer.parts, parts)
        XCTAssertEqual(resolved.steps[index].prayer.mode, .text)
        XCTAssertFalse(resolved.steps[index].isEmpty)
        XCTAssertEqual(morning.resolvingPrayers([]).steps[index].prayer.parts, [], "a missing prayer leaves the step as it is")

        let data = try XCTUnwrap(resolved.encoded())
        XCTAssertEqual(Routine.decode(data)?.steps[index].prayer.source, "prayer-a")

        // A prayer at noon doesn't say "Good morning".
        let texts = RoutinePhrases.items(for: prayer).map(\.text)
        XCTAssertFalse(texts.contains(RoutineSpeech.start))
        XCTAssertTrue(texts.contains(RoutineSpeech.prayerFinished))
        XCTAssertTrue(texts.contains("More words"))
        XCTAssertFalse(texts.contains("Words"), "known by heart")
        XCTAssertNil(RoutineSpeech.opening(prayer))
        XCTAssertEqual(RoutineSpeech.opening(.morning), RoutineSpeech.start)
        let old = Data(#"{"mode":"audio","parts":[]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(PrayerOptions.self, from: old).source, "")
    }

    func testIncantationList() throws {
        let file = RoutineAudioFile(id: "A1B2.mp3", title: "Evening", seconds: 185)
        let incantation = Routine.incantation(id: "incantation-a", title: "Evening", files: [file])
        XCTAssertTrue(incantation.isIncantation)
        XCTAssertFalse(incantation.isPrayer)
        XCTAssertFalse(Routine.morning.isIncantation)
        XCTAssertFalse(Routine.prayer(title: "P").isIncantation)
        XCTAssertEqual(incantation.logID, "routine.incantation-a")
        XCTAssertEqual(incantation.displayTitle, "Evening")
        XCTAssertEqual(incantation.audioStep?.affirmations.files, [file])
        XCTAssertEqual(incantation.estimatedSeconds, 185, accuracy: 0.1)
        XCTAssertEqual(Routine.incantation(title: "").displayTitle, tr("Incantation", "Incantation"))
        // An evening incantation doesn't say "Good morning" – and doesn't win the morning.
        XCTAssertNil(RoutineSpeech.opening(incantation))
        XCTAssertEqual(RoutineSpeech.closing(incantation), RoutineSpeech.incantationFinished)
        let run = RoutineRun(routineID: incantation.id, startedAt: Date(), seconds: 185,
                             steps: [RoutineStepResult(stepID: "incantation", kind: .audio, effect: .affirmation, title: "Evening",
                                                       start: 0, seconds: 185, status: .done)])
        XCTAssertNotEqual(RoutineReport.headline(run, isIncantation: true), RoutineReport.headline(run))
        XCTAssertEqual(incantation.endTitle, tr("End incantation", "Incantation beenden"))
        XCTAssertEqual(Routine.morning.endQuestion, tr("End the routine?", "Routine beenden?"))

        let data = try JSONEncoder().encode([incantation])
        XCTAssertEqual(try JSONDecoder().decode([Routine].self, from: data), [incantation])
    }

    func testMusicFromTheMusicApp() throws {
        let music = RoutineMusic.library(.playlist, id: 1234567890123, title: "Morning mix")
        XCTAssertTrue(music.isOn)
        XCTAssertEqual(music.libraryItem?.kind, .playlist)
        XCTAssertEqual(music.libraryItem?.id, 1234567890123)
        XCTAssertEqual(music.displayTitle, "Morning mix")
        XCTAssertFalse(music.hasOwnVolume)
        XCTAssertNil(RoutineMusic(source: .file, value: "a.mp3").libraryItem)
        XCTAssertNil(RoutineMusic(source: .library, value: "album:1").libraryItem)

        var step = Routine.newStep(.audio)
        XCTAssertTrue(step.isEmpty)
        step.music = music
        XCTAssertFalse(step.isEmpty, "a playlist alone is enough – it plays until you tap done")

        let data = try JSONEncoder().encode(step)
        XCTAssertEqual(try JSONDecoder().decode(RoutineStep.self, from: data).music, music)
        let unknown = Data(#"{"source":"spotify","value":"x"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(RoutineMusic.self, from: unknown).source, RoutineMusic.Source.none)
    }

    func testPhrasesForVoiceClips() {
        let texts = RoutinePhrases.items(for: .morning).map(\.text)
        XCTAssertEqual(texts.count, Set(texts).count, "each line once")
        for line in ["Good morning. Let’s go.", "Cold shower", "Halfway", "30 seconds left", "Done!", "Round 1", "Inhale", "Last one", "Goal reached! Keep going if you can."] {
            XCTAssertTrue(texts.contains(line), line)
        }
        XCTAssertTrue(RoutinePhrases.items(for: .morning).allSatisfy { $0.style == .motivational })

        var routine = Routine.morning
        routine.steps[5].prayer.parts = [PrayerPart(id: "a", text: "Learned already", spoken: false), PrayerPart(id: "b", text: "Still reading this")]
        routine.steps[6].affirmations.text = "I am ready.\n\nI am calm."
        routine.steps[5].isEnabled = true
        routine.steps[6].isEnabled = true
        let items = RoutinePhrases.items(for: routine)
        XCTAssertFalse(items.contains { $0.text == "Learned already" }, "learned parts are not spoken")
        XCTAssertEqual(items.first { $0.text == "Still reading this" }?.style, .prayerful)
        XCTAssertTrue(items.contains { $0.text == "I am calm." && $0.style == .motivational })
    }

    // MARK: Report

    private var run: RoutineRun {
        RoutineRun(routineID: "morning", startedAt: Date(timeIntervalSince1970: 0), seconds: 1500, steps: [
            RoutineStepResult(stepID: "water", kind: .check, effect: .water, title: "Water", start: 0, seconds: 40, status: .done),
            RoutineStepResult(stepID: "cold-shower", kind: .timer, effect: .cold, title: "Cold shower", start: 60, seconds: 120, target: 120, status: .done),
            RoutineStepResult(stepID: "teeth", kind: .check, effect: .teeth, title: "Brush teeth", start: 200, seconds: 0, status: .skipped),
            RoutineStepResult(stepID: "plank", kind: .challenge, effect: .plank, title: "Plank", start: 300, seconds: 330, target: 300, status: .done),
            RoutineStepResult(stepID: "breathing", kind: .breathing, effect: .wimHof, title: "Breathing", start: 700, seconds: 600, status: .done,
                              breaths: 90, holds: [60, 80, 95]),
        ])
    }

    func testHardFacts() throws {
        let facts = RoutineReport.hardFacts(run, streak: 12, previousBest: RoutineBests(plank: 300, cold: 120, hold: 0), heart: nil)
        let byID = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0) })
        XCTAssertEqual(byID["time"]?.value, "25:00")
        XCTAssertEqual(byID["steps"]?.value, "4/5")
        XCTAssertEqual(byID["streak"]?.value, "12 days")
        XCTAssertEqual(byID["plank"]?.value, "5:30")
        XCTAssertEqual(byID["plank"]?.detail, "New record!")
        XCTAssertEqual(byID["cold"]?.detail, "Best 2:00")
        XCTAssertEqual(byID["breaths"]?.value, "90")
        XCTAssertEqual(byID["hold"]?.value, "1:35")
        XCTAssertEqual(byID["hold"]?.detail, "", "the breath hold is a plain value – never a record")
        XCTAssertNil(byID["pulse"], "no pulse without the watch")
        XCTAssertEqual(RoutineReport.headline(run), "Good start")

        // Even a longer hold than ever before is no record (plank and cold keep theirs).
        let longer = RoutineReport.hardFacts(run, streak: 1, previousBest: RoutineBests(plank: 0, cold: 0, hold: 60), heart: nil)
        XCTAssertEqual(longer.first { $0.id == "hold" }?.detail, "")
        XCTAssertFalse(longer.contains { $0.detail.contains("record") && $0.id == "hold" })
    }

    func testHeadlineIsCalm() {
        var complete = run
        complete.steps[2].status = .done
        XCTAssertEqual(RoutineReport.headline(complete), "Morning routine complete")
        AppLanguage.chosen = .de
        XCTAssertEqual(RoutineReport.headline(complete), "Morgenroutine abgeschlossen")
        XCTAssertEqual(RoutineReport.headline(run), "Guter Start", "partial runs keep their headline")
    }

    func testSoftFactsUseYourNumbers() throws {
        let heart = HeartRateSummary(start: 62, end: 70, average: 84, low: 60, high: 128, samples: [])
        let pulses = RoutineReport.pulses([HeartRateSample(t: 90, bpm: 110), HeartRateSample(t: 150, bpm: 128), HeartRateSample(t: 400, bpm: 100)], run: run)
        XCTAssertEqual(pulses["cold-shower"], StepPulse(average: 119, peak: 128))
        XCTAssertEqual(pulses["plank"], StepPulse(average: 100, peak: 100))
        XCTAssertNil(pulses["water"])

        let facts = RoutineReport.softFacts(run, streak: 12, previousBest: RoutineBests(plank: 300), heart: heart, pulses: pulses)
        let byID = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0) })
        XCTAssertNil(byID["soft-teeth"], "skipped steps say nothing")
        let cold = try XCTUnwrap(byID["soft-cold"])
        XCTAssertEqual(cold.title, "2:00 of cold")
        XCTAssertTrue(cold.detail.contains("4× as long"), cold.detail)
        XCTAssertTrue(cold.detail.contains("up to 128"), cold.detail)
        XCTAssertFalse(cold.source.isEmpty)
        let plank = try XCTUnwrap(byID["soft-plank"])
        XCTAssertEqual(plank.title, "Held 5:30 – 110 % of your goal")
        XCTAssertTrue(plank.detail.contains("New record: +0:30!"), plank.detail)
        let breathing = try XCTUnwrap(byID["soft-breathing"])
        XCTAssertEqual(breathing.title, "90 breaths · longest hold 1:35")
        XCTAssertFalse(breathing.detail.contains("longer"), "no round-to-round gain for the breath hold: \(breathing.detail)")
        XCTAssertTrue(breathing.detail.contains("as long as it feels comfortable"), breathing.detail)
        XCTAssertEqual(byID["soft-heart"]?.title, "Pulse 62 → 128 → 70")
        XCTAssertEqual(byID["soft-habit"]?.title, "12 days in a row")
        let habit = byID["soft-habit"]?.detail ?? ""
        XCTAssertTrue(habit.contains("66 days"), habit)
        XCTAssertFalse(habit.contains("to go"), "no countdown to a research average: \(habit)")
        XCTAssertTrue(facts.allSatisfy { !$0.source.isEmpty }, "every soft fact names its research")

        AppLanguage.chosen = .de
        let german = RoutineReport.softFacts(run, streak: 70, previousBest: RoutineBests(), heart: nil)
        XCTAssertEqual(german.first { $0.id == "soft-plank" }?.title, "5:30 gehalten – 110 % deines Ziels")
        XCTAssertEqual(german.first { $0.id == "soft-habit" }?.title, "70 Tage in Folge")
        XCTAssertEqual(RoutineReport.softFacts(run, streak: 1, previousBest: RoutineBests(), heart: nil).first { $0.id == "soft-habit" }?.title, "1 Tag in Folge")
        XCTAssertEqual(RoutineReport.number(2.5), "2,5")
    }

    func testBestsAcrossRuns() {
        var other = run
        other.steps[3].seconds = 200
        other.steps[1].seconds = 150
        let best = RoutineBests.from([run, other])
        XCTAssertEqual(best.plank, 330)
        XCTAssertEqual(best.cold, 150)
        XCTAssertEqual(best.hold, 0, "no breath-hold record – the longest hold is a plain value, never a best to beat")
    }

    // MARK: Journal and Thalia

    func testRoutineKind() {
        XCTAssertEqual(PracticeKind.parse("Morgenroutine"), .routine)
        XCTAssertEqual(MariaExchange.title(of: .routine), "Routine")
        let start = ISO8601DateFormatter().date(from: "2026-11-22T06:30:00+01:00")!
        let sessions = [
            MariaExchangeSession(uuid: "R1", startedAt: start, durationSeconds: 1500, kindRaw: "routine", title: "Morgenroutine"),
            MariaExchangeSession(uuid: "B1", startedAt: start.addingTimeInterval(3600), durationSeconds: 300, kindRaw: "breathing"),
        ]
        let facts = MariaExchange.facts(from: sessions, timeZone: TimeZone(identifier: "Europe/Vienna")!)["2026-11-22"] ?? []
        XCTAssertEqual(facts.filter { $0.kind == "habit.done" }.map(\.ref).sorted(), ["kind-breathing", "kind-routine"])
        XCTAssertEqual(facts.first { $0.kind == "value" }?.value, 5, "the routine counts as done, not as mindful minutes")
    }
}
