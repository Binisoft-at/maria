import XCTest
@testable import MariaCore

/// The Mind and Soul score: hand-computed cases, missing data, the seven-day window, merging and determinism.
final class MindScoreTests: XCTestCase {
    private let today = "2026-12-24"
    private let settings = MindScoreSettings(dailyGoalMinutes: 15, hasGoals: false)

    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func day(_ offset: Int) -> String {
        MindDays.day(today, adding: offset) ?? today
    }

    private func report(_ days: [MindDayInput], weekly: [MindWeeklyCheck] = [], settings: MindScoreSettings? = nil,
                        on reportDay: String? = nil) -> MindScoreReport {
        MindScoreEngine.report(for: reportDay ?? today, days: days, weekly: weekly, settings: settings ?? self.settings)
    }

    private func component(_ score: MindScore, _ id: String) -> MindComponent? {
        score.components.first { $0.id == id }
    }

    private func value(_ score: MindScore, _ id: String) -> Int? {
        component(score, id)?.value
    }

    private func weekly(on day: String, _ answers: [MindWeeklyItem: Int], hour: Double = 12,
                        id: UUID = UUID()) -> MindWeeklyCheck {
        var raw: [String: Int] = [:]
        for (item, value) in answers { raw[item.rawValue] = value }
        let date = Date(timeIntervalSince1970: 1_798_000_000 + hour * 3600)
        return MindWeeklyCheck(id: id, date: date, day: day, answers: raw)
    }

    private let fullWeekly: [MindWeeklyItem: Int] = [
        .calm: 4, .energy: 3, .focus: 5, .goals: 2,
        .meaning: 5, .connection: 4, .gratitude: 3, .values: 1,
    ]

    /// Three days with check-ins, sessions, the routine, the journal and goal minutes (no weekly check).
    private var mixedDays: [MindDayInput] {
        [
            MindDayInput(day: day(0), checkIns: [MindCheckInSignal(energy: 2, pleasantness: 4, mindStates: ["clear"])],
                         sessionMoodsAfter: [5], moodLifts: [2], mindfulMinutes: 15, goalMinutes: 10,
                         routinePlanned: true, routineDone: true),
            MindDayInput(day: day(-1), mindfulMinutes: 30, routinePlanned: true, routineDone: false, journalEntries: 1,
                         journalMoods: [3], journalMeaning: [4], gratitudeNotes: 1),
            MindDayInput(day: day(-2),
                         checkIns: [MindCheckInSignal(energy: 4, pleasantness: 1,
                                                      mindStates: ["racing", "worried", "scattered", "heavy", "foggy"])],
                         mindfulMinutes: 7.5, heartPractices: 1),
        ]
    }

    // MARK: - Missing data

    func testNoDataGivesNoNumbersButHints() {
        let r = report([])
        XCTAssertEqual(r.day, today)
        XCTAssertNil(r.mind.value)
        XCTAssertNil(r.soul.value)
        XCTAssertEqual(r.mind.coverage, 0)
        XCTAssertEqual(r.soul.coverage, 0)
        XCTAssertEqual(r.mind.missingHint,
                       "Do a few check-ins or the weekly check, then Maria can show your Mind score.")
        XCTAssertEqual(r.soul.missingHint,
                       "Do the weekly check or rate in your journal how meaningful the day felt, then Maria can show your Soul score.")
        XCTAssertEqual(r.mind.components.map(\.id), ["mood", "calm", "practice", "lift", "rhythm", "goals", "weekly"])
        XCTAssertEqual(r.soul.components.map(\.id), ["meaning", "connection", "gratitude", "values", "stillness"])
        XCTAssertTrue((r.mind.components + r.soul.components).allSatisfy { $0.value == nil })
        XCTAssertTrue((r.mind.components + r.soul.components).allSatisfy { !$0.detail.isEmpty && !$0.title.isEmpty })
        XCTAssertEqual(r.mind.components.map(\.weight), [0.25, 0.15, 0.15, 0.05, 0.10, 0.10, 0.20])
        XCTAssertEqual(r.soul.components.map(\.weight), [0.25, 0.20, 0.20, 0.15, 0.20])
        XCTAssertEqual(r.mind.components.map(\.weight).reduce(0, +), 1, accuracy: 1e-9)
        XCTAssertEqual(r.soul.components.map(\.weight).reduce(0, +), 1, accuracy: 1e-9)
        XCTAssertEqual(component(r.mind, "weekly")?.detail, "No weekly check yet.")
        XCTAssertEqual(r[.mind], r.mind)
        XCTAssertEqual(r[.soul], r.soul)
    }

    func testMalformedDayGivesNoNumbers() {
        let days = [MindDayInput(day: today, checkIns: [MindCheckInSignal(energy: 3, pleasantness: 5)])]
        for bad in ["2026-13-01", "2026-02-30", "24.12.2026", ""] {
            let r = MindScoreEngine.report(for: bad, days: days, weekly: [weekly(on: today, fullWeekly)], settings: settings)
            XCTAssertNil(r.mind.value, bad)
            XCTAssertNil(r.soul.value, bad)
            XCTAssertNotNil(r.mind.missingHint, bad)
            XCTAssertEqual(r.mind.components.count, 7, bad)
        }
    }

    // MARK: - Hand-computed cases

    func testCheckInsOnlyGiveMindButNoSoul() {
        let r = report([MindDayInput(day: today, checkIns: [
            MindCheckInSignal(energy: 3, pleasantness: 4, mindStates: ["clear"]),
            MindCheckInSignal(energy: 4, pleasantness: 2, mindStates: ["racing", "worried"]),
        ])])
        // mood (4, 2) → 50; calm: 100 + 15 → 100 and 100 − 36 − 25 = 39 → 69.5; practice 0 (activity, no minutes).
        XCTAssertEqual(value(r.mind, "mood"), 50)
        XCTAssertEqual(value(r.mind, "calm"), 70)
        XCTAssertEqual(value(r.mind, "practice"), 0)
        XCTAssertNil(value(r.mind, "lift"))
        XCTAssertNil(value(r.mind, "rhythm"))
        XCTAssertNil(value(r.mind, "goals"))
        XCTAssertNil(value(r.mind, "weekly"))
        XCTAssertEqual(r.mind.coverage, 0.55)
        // (25·50 + 15·69.5 + 15·0) / 55 = 41.68
        XCTAssertEqual(r.mind.value, 42)
        XCTAssertNil(r.mind.missingHint)

        XCTAssertNil(r.soul.value)
        XCTAssertEqual(r.soul.coverage, 0)
        XCTAssertNotNil(r.soul.missingHint)

        XCTAssertEqual(component(r.mind, "mood")?.detail, "2 check-ins, mood 3.0 of 5 on average")
        XCTAssertEqual(component(r.mind, "calm")?.detail, "2 check-ins, 1 with a restless mind")
        XCTAssertEqual(component(r.mind, "practice")?.detail, "0 min in 7 days, daily goal of 15 min met on no day")
    }

    func testWeeklyOnlyGivesBoth() {
        let r = report([], weekly: [weekly(on: day(-3), fullWeekly)])
        // Mind: weekly (calm 4, energy 3, focus 5) → 75, goals 2 → 25; (20·75 + 10·25) / 30 = 58.3
        XCTAssertEqual(value(r.mind, "weekly"), 75)
        XCTAssertEqual(value(r.mind, "goals"), 25)
        XCTAssertNil(value(r.mind, "practice"), "a weekly check alone is no practice data")
        XCTAssertEqual(r.mind.coverage, 0.3)
        XCTAssertEqual(r.mind.value, 58)
        // Soul: meaning 100, connection 75, gratitude 50, values 0; (2500 + 1500 + 1000 + 0) / 80 = 62.5
        XCTAssertEqual(value(r.soul, "meaning"), 100)
        XCTAssertEqual(value(r.soul, "connection"), 75)
        XCTAssertEqual(value(r.soul, "gratitude"), 50)
        XCTAssertEqual(value(r.soul, "values"), 0)
        XCTAssertNil(value(r.soul, "stillness"))
        XCTAssertEqual(r.soul.coverage, 0.8)
        XCTAssertEqual(r.soul.value, 63)

        XCTAssertEqual(component(r.mind, "weekly")?.detail, "Weekly check 3 days ago: calm 4, energy 3, focus 5 (of 5)")
        XCTAssertEqual(component(r.soul, "connection")?.detail, "Weekly check 3 days ago: 4 of 5")
        XCTAssertEqual(component(r.soul, "meaning")?.detail, "Weekly check 5 of 5")
    }

    func testMissingComponentsAreRenormalised() {
        let r = report(mixedDays, settings: MindScoreSettings(dailyGoalMinutes: 15, hasGoals: true))
        // mood (4, 1, 5, 3) → 56.25; calm (100, 3) → 51.5; practice (1 + 1 + 0.5) / 7 → 35.7; lift +2 → 100;
        // rhythm 1 of 2 → 50; goals 1 day of 4 → 25; weekly missing.
        XCTAssertEqual(value(r.mind, "mood"), 56)
        XCTAssertEqual(value(r.mind, "calm"), 52)
        XCTAssertEqual(value(r.mind, "practice"), 36)
        XCTAssertEqual(value(r.mind, "lift"), 100)
        XCTAssertEqual(value(r.mind, "rhythm"), 50)
        XCTAssertEqual(value(r.mind, "goals"), 25)
        XCTAssertNil(value(r.mind, "weekly"))
        XCTAssertEqual(r.mind.coverage, 0.8)
        // (1406.25 + 772.5 + 535.71 + 500 + 500 + 250) / 80 = 49.56
        XCTAssertEqual(r.mind.value, 50)

        // meaning journal 4 → 75; gratitude 1 day of 3 → 33.3; stillness 2 days of 4 → 50.
        XCTAssertEqual(value(r.soul, "meaning"), 75)
        XCTAssertNil(value(r.soul, "connection"))
        XCTAssertEqual(value(r.soul, "gratitude"), 33)
        XCTAssertNil(value(r.soul, "values"))
        XCTAssertEqual(value(r.soul, "stillness"), 50)
        XCTAssertEqual(r.soul.coverage, 0.65)
        // (1875 + 666.67 + 1000) / 65 = 54.49
        XCTAssertEqual(r.soul.value, 54)

        XCTAssertEqual(component(r.mind, "mood")?.detail, "2 check-ins, 1 session, 1 journal entry, mood 3.3 of 5 on average")
        XCTAssertEqual(component(r.mind, "practice")?.detail, "53 min in 7 days, daily goal of 15 min met on 2 days")
        XCTAssertEqual(component(r.mind, "lift")?.detail, "1 session with mood before and after, +2.0")
        XCTAssertEqual(component(r.mind, "rhythm")?.detail, "Done on 1 of 2 planned days")
        XCTAssertEqual(component(r.mind, "goals")?.detail, "Practice for your goals on 1 day")
        XCTAssertEqual(component(r.soul, "stillness")?.detail, "Journal or heart practice on 2 of 7 days")
        XCTAssertEqual(component(r.soul, "gratitude")?.detail, "Gratitude on 1 day")

        // The same week with a weekly check: every Mind part counts now.
        let full = report(mixedDays, weekly: [weekly(on: today, fullWeekly)],
                          settings: MindScoreSettings(dailyGoalMinutes: 15, hasGoals: true))
        XCTAssertEqual(full.mind.coverage, 1)
        // goals (25 + 25) / 2 = 25; weekly 75: (3964.46 + 20·75) / 100 = 54.6
        XCTAssertEqual(value(full.mind, "goals"), 25)
        XCTAssertEqual(full.mind.value, 55)
        XCTAssertEqual(component(full.mind, "goals")?.detail, "Weekly check 2 of 5, practice for your goals on 1 day")
        // meaning (100 + 75) / 2 = 87.5; gratitude max(50, 33.3) = 50; all Soul parts.
        XCTAssertEqual(value(full.soul, "meaning"), 88)
        XCTAssertEqual(value(full.soul, "gratitude"), 50)
        XCTAssertEqual(full.soul.coverage, 1)
        // (25·87.5 + 20·75 + 20·50 + 15·0 + 20·50) / 100 = 56.875
        XCTAssertEqual(full.soul.value, 57)
        XCTAssertEqual(component(full.mind, "weekly")?.detail, "Weekly check today: calm 4, energy 3, focus 5 (of 5)")
    }

    func testTooLittleDataGivesNoNumber() {
        // A gratitude practice alone: Soul has data (gratitude, stillness) but no self-report.
        let r = report([MindDayInput(day: today, gratitudeNotes: 1, heartPractices: 1)])
        XCTAssertEqual(value(r.soul, "gratitude"), 33)
        XCTAssertEqual(value(r.soul, "stillness"), 25)
        XCTAssertEqual(r.soul.coverage, 0.4)
        XCTAssertNil(r.soul.value, "no self-report, no number")
        XCTAssertNotNil(r.soul.missingHint)
        // Mind: practice only, no self-report.
        XCTAssertEqual(value(r.mind, "practice"), 0)
        XCTAssertNil(r.mind.value)

        // A weekly check with only the calm statement: 20 % is too little.
        let thin = report([], weekly: [weekly(on: today, [.calm: 5])])
        XCTAssertEqual(value(thin.mind, "weekly"), 100)
        XCTAssertEqual(thin.mind.coverage, 0.2)
        XCTAssertNil(thin.mind.value)
        XCTAssertEqual(component(thin.mind, "goals")?.detail, "Skipped in the weekly check.")
        XCTAssertEqual(component(report([]).mind, "goals")?.detail, "Choose goals in Maria or do the weekly check to fill this.")
        XCTAssertEqual(component(thin.soul, "connection")?.detail, "Skipped in the weekly check.")
    }

    func testValuesAreClamped() {
        let r = report([MindDayInput(day: today,
                                     checkIns: [MindCheckInSignal(energy: 3, pleasantness: 5, mindStates: ["clear"])],
                                     moodLifts: [4, 4], mindfulMinutes: 600)])
        XCTAssertEqual(value(r.mind, "calm"), 100, "100 + 15 for clear stays at 100")
        XCTAssertEqual(value(r.mind, "lift"), 100, "50 + 25·4 stays at 100")
        XCTAssertEqual(value(r.mind, "practice"), 14, "one day can fill at most its own share")
        // (25·100 + 15·100 + 15·14.29 + 5·100) / 60 = 78.57
        XCTAssertEqual(r.mind.value, 79)

        let low = report([MindDayInput(day: today,
                                       checkIns: [MindCheckInSignal(energy: 5, pleasantness: 1,
                                                                    mindStates: MindState.allCases.map(\.rawValue).filter { $0 != "clear" })],
                                       moodLifts: [-4])])
        XCTAssertEqual(value(low.mind, "calm"), 3, "at most four restless states count: 100 − 72 − 25")
        XCTAssertEqual(value(low.mind, "lift"), 0, "50 − 25·4 stays at 0")
        XCTAssertEqual(value(low.mind, "mood"), 0)
        XCTAssertEqual(low.mind.value, 1)
        for score in [r.mind, r.soul, low.mind, low.soul] {
            if let v = score.value { XCTAssertTrue((0...100).contains(v)) }
            for c in score.components { if let v = c.value { XCTAssertTrue((0...100).contains(v), c.id) } }
        }
    }

    func testRatingsOutsideTheScaleAreIgnored() {
        let r = report([MindDayInput(day: today,
                                     checkIns: [MindCheckInSignal(energy: 3, pleasantness: 0),
                                                MindCheckInSignal(energy: 9, pleasantness: 4),
                                                MindCheckInSignal(energy: 3, pleasantness: 7)],
                                     sessionMoodsAfter: [0, 6, 5], moodLifts: [7, -9],
                                     journalMoods: [9, -1], journalMeaning: [0, 6])])
        // Only the session mood 5 and the pleasantness 4 count for mood: (100 + 75) / 2.
        XCTAssertEqual(value(r.mind, "mood"), 88)
        XCTAssertEqual(component(r.mind, "mood")?.detail, "1 check-in, 1 session, mood 4.5 of 5 on average")
        XCTAssertNil(value(r.mind, "calm"), "check-ins off the scale don't count for calm")
        XCTAssertNil(value(r.mind, "lift"), "lifts beyond ±4 can't come from 1…5 moods")
        XCTAssertNil(value(r.soul, "meaning"))
        XCTAssertNil(r.soul.value, "a meaning rating off the scale is no self-report")

        let weeklyOff = report([], weekly: [weekly(on: today, [.calm: 0, .energy: 6, .focus: 3, .goals: 5,
                                                              .meaning: 9, .connection: 2])])
        XCTAssertEqual(value(weeklyOff.mind, "weekly"), 50, "only focus counts")
        XCTAssertEqual(component(weeklyOff.mind, "weekly")?.detail, "Weekly check today: focus 3 (of 5)")
        XCTAssertNil(value(weeklyOff.soul, "meaning"))
        XCTAssertEqual(value(weeklyOff.soul, "connection"), 25)
    }

    func testBrokenAmountsCountAsNothing() {
        let r = report([MindDayInput(day: today, checkIns: [MindCheckInSignal(energy: 3, pleasantness: 3)],
                                     mindfulMinutes: -30, goalMinutes: .nan, journalEntries: -2, gratitudeNotes: -1,
                                     heartPractices: -5)],
                       settings: MindScoreSettings(dailyGoalMinutes: .nan, hasGoals: true))
        XCTAssertEqual(value(r.mind, "practice"), 0)
        XCTAssertEqual(value(r.mind, "goals"), 0)
        XCTAssertNil(value(r.soul, "stillness"))
        XCTAssertNil(value(r.soul, "gratitude"))
        XCTAssertNotNil(r.mind.value)

        let zeroGoal = report([MindDayInput(day: today, checkIns: [MindCheckInSignal(energy: 3, pleasantness: 3)],
                                            mindfulMinutes: 0.5)],
                              settings: MindScoreSettings(dailyGoalMinutes: 0))
        XCTAssertEqual(value(zeroGoal.mind, "practice"), 7, "a goal below one minute counts as one: 0.5 / 7")

        let huge = report([MindDayInput(day: today, checkIns: [MindCheckInSignal(energy: 3, pleasantness: 3)],
                                        mindfulMinutes: 1e300),
                           MindDayInput(day: today, mindfulMinutes: .infinity)],
                          settings: MindScoreSettings(dailyGoalMinutes: 1e200 + 0.5))
        XCTAssertEqual(value(huge.mind, "practice"), 14)
        XCTAssertEqual(component(huge.mind, "practice")?.detail, "1440 min in 7 days, daily goal of 1440 min met on 1 day")
    }

    // MARK: - Window

    func testInputsOutsideTheWindowAreIgnored() {
        let inside = [MindDayInput(day: day(-6), checkIns: [MindCheckInSignal(energy: 3, pleasantness: 5)])]
        let outside = [
            MindDayInput(day: day(-7), checkIns: [MindCheckInSignal(energy: 5, pleasantness: 1, mindStates: ["racing"])],
                         sessionMoodsAfter: [1], mindfulMinutes: 60, journalEntries: 3, journalMeaning: [1]),
            MindDayInput(day: day(1), checkIns: [MindCheckInSignal(energy: 5, pleasantness: 1)], journalMeaning: [1]),
            MindDayInput(day: "2026-12-24T08:00", checkIns: [MindCheckInSignal(energy: 1, pleasantness: 1)]),
            MindDayInput(day: "garbage", journalMeaning: [1]),
        ]
        XCTAssertEqual(report(inside + outside), report(inside))
        XCTAssertNil(report(outside).mind.value)
        XCTAssertNil(report(outside).soul.value)
        XCTAssertNil(value(report(outside).mind, "practice"), "nothing inside the window, not even practice")
        XCTAssertEqual(report(inside).mind.value, 73)
    }

    func testDuplicateDaysAreMerged() {
        let a = MindCheckInSignal(energy: 3, pleasantness: 4)
        let b = MindCheckInSignal(energy: 2, pleasantness: 2, mindStates: ["heavy"])
        let split = [
            MindDayInput(day: today, checkIns: [a], sessionMoodsAfter: [4], mindfulMinutes: 10, goalMinutes: 5,
                         routinePlanned: true, journalEntries: 1, journalMeaning: [3]),
            MindDayInput(day: day(-3), heartPractices: 1),
            MindDayInput(day: today, checkIns: [b], moodLifts: [1], mindfulMinutes: 10, routineDone: true,
                         journalMoods: [5], gratitudeNotes: 2, heartPractices: 1),
        ]
        let merged = [
            MindDayInput(day: today, checkIns: [a, b], sessionMoodsAfter: [4], moodLifts: [1], mindfulMinutes: 20,
                         goalMinutes: 5, routinePlanned: true, routineDone: true, journalEntries: 1, journalMoods: [5],
                         journalMeaning: [3], gratitudeNotes: 2, heartPractices: 1),
            MindDayInput(day: day(-3), heartPractices: 1),
        ]
        let settings = MindScoreSettings(dailyGoalMinutes: 15, hasGoals: true)
        XCTAssertEqual(report(split, settings: settings), report(merged, settings: settings))
        let r = report(split, settings: settings)
        XCTAssertEqual(value(r.mind, "practice"), 14, "10 + 10 minutes fill the day's goal once")
        XCTAssertEqual(value(r.mind, "rhythm"), 100, "planned in one input, done in the other")
        XCTAssertEqual(component(r.mind, "calm")?.detail, "2 check-ins, 1 with a restless mind")
    }

    func testWeeklyCheckMustBeRecent() {
        let r13 = report([], weekly: [weekly(on: day(-13), fullWeekly)])
        XCTAssertEqual(value(r13.mind, "weekly"), 75, "13 days ago still counts")
        XCTAssertEqual(component(r13.mind, "weekly")?.detail, "Weekly check 13 days ago: calm 4, energy 3, focus 5 (of 5)")

        let r14 = report([], weekly: [weekly(on: day(-14), fullWeekly)])
        XCTAssertNil(value(r14.mind, "weekly"), "14 days ago is too old")
        XCTAssertNil(r14.soul.value)
        XCTAssertEqual(component(r14.mind, "weekly")?.detail, "No weekly check in the last 14 days.")

        let future = report([], weekly: [weekly(on: day(1), fullWeekly)])
        XCTAssertNil(value(future.mind, "weekly"), "a check after the report day doesn't count")
        XCTAssertNil(future.soul.value)
        XCTAssertEqual(component(future.mind, "weekly")?.detail, "No weekly check yet.", "not yet on the report day")

        // The newest check within the 14 days wins; on the same day the later one.
        let older = weekly(on: day(-5), [.calm: 1, .meaning: 1])
        let newer = weekly(on: day(-2), [.calm: 5, .meaning: 5], hour: 8)
        let sameDayLater = weekly(on: day(-2), [.calm: 3, .meaning: 3], hour: 20)
        let tomorrow = weekly(on: day(1), [.calm: 1, .meaning: 1])
        let picked = report([], weekly: [older, newer, tomorrow, sameDayLater])
        XCTAssertEqual(value(picked.mind, "weekly"), 50)
        XCTAssertEqual(value(picked.soul, "meaning"), 50)
        XCTAssertEqual(report([], weekly: [older, newer]).soul.components.first?.value, 100)

        // A check with no valid answers is skipped for an older one.
        let empty = weekly(on: day(-1), [.calm: 0])
        XCTAssertEqual(value(report([], weekly: [empty, older]).mind, "weekly"), 0)
        // A check with a broken day is ignored.
        XCTAssertNil(value(report([], weekly: [weekly(on: "2026-12-32", fullWeekly)]).mind, "weekly"))
    }

    // MARK: - History and trend

    func testHistoryAndTrend() {
        let days = [
            MindDayInput(day: day(-7), checkIns: [MindCheckInSignal(energy: 3, pleasantness: 2)]),
            MindDayInput(day: today, checkIns: [MindCheckInSignal(energy: 3, pleasantness: 5)]),
        ]
        let history = MindScoreEngine.history(endingOn: today, count: 8, days: days, weekly: [], settings: settings)
        XCTAssertEqual(history.map(\.day), MindDays.window(endingOn: today, count: 8))
        XCTAssertEqual(history.first?.day, day(-7))
        XCTAssertEqual(history.last?.day, today)
        // 7 days ago: mood 25, calm 100, practice 0 → 38.6; today: mood 100, calm 100, practice 0 → 72.7.
        XCTAssertEqual(history.first?.mind.value, 39)
        XCTAssertEqual(history.last?.mind.value, 73)
        XCTAssertEqual(history[1].mind.value, 39, "the day after still sees the check-in in its window")
        XCTAssertEqual(MindScoreEngine.trend(history, side: .mind), 34)
        XCTAssertNil(MindScoreEngine.trend(history, side: .soul), "no Soul values")
        XCTAssertNil(MindScoreEngine.trend(Array(history.dropFirst()), side: .mind), "seven reports are too short")
        XCTAssertNil(MindScoreEngine.trend([], side: .mind))

        // Each history entry is the report for its day.
        for entry in history {
            XCTAssertEqual(entry, MindScoreEngine.report(for: entry.day, days: days, weekly: [], settings: settings))
        }

        // A longer history compares with the report seven positions before the last.
        let long = MindScoreEngine.history(endingOn: today, count: 28, days: days, weekly: [], settings: settings)
        XCTAssertEqual(long.count, 28)
        XCTAssertEqual(MindScoreEngine.trend(long, side: .mind), 34)
        XCTAssertNil(long.first?.mind.value)
        XCTAssertNil(MindScoreEngine.trend(MindScoreEngine.history(endingOn: day(-1), count: 8, days: days, weekly: [],
                                                                   settings: settings), side: .mind),
                     "the value seven days earlier is missing")
        XCTAssertEqual(MindScoreEngine.history(endingOn: "bad", count: 8, days: days, weekly: [], settings: settings), [])
        XCTAssertEqual(MindScoreEngine.history(endingOn: today, count: 0, days: days, weekly: [], settings: settings), [])
    }

    func testTrendFromHandMadeReports() {
        func made(_ mind: Int?, _ soul: Int?) -> MindScoreReport {
            MindScoreReport(day: today, mind: MindScore(side: .mind, value: mind, coverage: 1, components: []),
                            soul: MindScore(side: .soul, value: soul, coverage: 1, components: []))
        }
        let history = [made(60, 40), made(10, 10), made(10, 10), made(10, 10), made(10, 10), made(10, 10),
                       made(10, 10), made(10, 10), made(52, nil)]
        XCTAssertEqual(MindScoreEngine.trend(history, side: .mind), 42, "history[count − 8] is the second entry")
        XCTAssertNil(MindScoreEngine.trend(history, side: .soul))
        XCTAssertEqual(MindScoreEngine.trend(Array(history.dropFirst()), side: .mind), 42)
    }

    // MARK: - Determinism

    func testSameInputSameNumbersInAnyOrder() {
        let checks = [weekly(on: day(-2), fullWeekly), weekly(on: day(-9), [.calm: 1, .values: 5])]
        let settings = MindScoreSettings(dailyGoalMinutes: 12.5, hasGoals: true)
        let days = mixedDays + [MindDayInput(day: today, mindfulMinutes: 0.1), MindDayInput(day: today, mindfulMinutes: 0.2),
                                MindDayInput(day: day(-4), mindfulMinutes: 0.3, goalMinutes: 0.3)]
        let first = report(days, weekly: checks, settings: settings)
        XCTAssertEqual(first, report(days, weekly: checks, settings: settings))
        XCTAssertEqual(first, report(days.reversed(), weekly: checks.reversed(), settings: settings))
        var generator = SeededGenerator(seed: 7)
        for _ in 0..<20 {
            XCTAssertEqual(first, report(days.shuffled(using: &generator), weekly: checks.shuffled(using: &generator),
                                         settings: settings))
        }
        XCTAssertNotNil(first.mind.value)
        XCTAssertNotNil(first.soul.value)

        // The report survives a JSON round trip unchanged (it is stored and synced as JSON).
        let data = try? JSONEncoder().encode(first)
        XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(MindScoreReport.self, from: $0) }, first)
        XCTAssertEqual(MindScoreReport.version, 1)
        XCTAssertEqual(MindScoreEngine.windowDays, 7)
    }

    // MARK: - Language

    func testTextsFollowTheAppLanguage() {
        AppLanguage.chosen = .de
        let r = report(mixedDays, weekly: [weekly(on: day(-3), fullWeekly)],
                       settings: MindScoreSettings(dailyGoalMinutes: 15, hasGoals: true))
        XCTAssertEqual(r.mind.components.map(\.title),
                       ["Stimmung", "Ruhe", "Übung", "Wirkung der Übungen", "Morgenroutine", "Ziele", "Wochen-Check"])
        XCTAssertEqual(r.soul.components.map(\.title), ["Sinn", "Verbundenheit", "Dankbarkeit", "Werte", "Stille & Herz"])
        XCTAssertEqual(component(r.mind, "mood")?.detail,
                       "2 Check-ins, 1 Sitzung, 1 Tagebucheintrag, Stimmung im Schnitt 3,3 von 5")
        XCTAssertEqual(component(r.mind, "calm")?.detail, "2 Check-ins, 1 davon mit unruhigem Kopf")
        XCTAssertEqual(component(r.mind, "practice")?.detail, "53 Min. in 7 Tagen, Tagesziel von 15 Min. an 2 Tagen erreicht")
        XCTAssertEqual(component(r.mind, "lift")?.detail, "1 Sitzung mit Stimmung davor und danach, +2,0")
        XCTAssertEqual(component(r.mind, "rhythm")?.detail, "An 1 von 2 geplanten Tagen gemacht")
        XCTAssertEqual(component(r.mind, "goals")?.detail, "Wochen-Check 2 von 5, Übung für deine Ziele an 1 Tag")
        XCTAssertEqual(component(r.mind, "weekly")?.detail, "Wochen-Check vor 3 Tagen: Ruhe 4, Energie 3, Fokus 5 (von 5)")
        XCTAssertEqual(component(r.soul, "meaning")?.detail, "Wochen-Check 5 von 5, 1 Tagebuch-Bewertung 4,0 von 5")
        XCTAssertEqual(component(r.soul, "gratitude")?.detail, "Wochen-Check 3 von 5, Dankbarkeit an 1 Tag")
        XCTAssertEqual(component(r.soul, "connection")?.detail, "Wochen-Check vor 3 Tagen: 4 von 5")
        XCTAssertEqual(component(r.soul, "stillness")?.detail, "Tagebuch oder Herzensübung an 2 von 7 Tagen")

        let empty = report([])
        XCTAssertEqual(empty.mind.missingHint,
                       "Mach ein paar Check-ins oder den Wochen-Check, dann kann Maria deinen Mind-Wert zeigen.")
        XCTAssertEqual(empty.soul.missingHint,
                       "Mach den Wochen-Check oder bewerte im Tagebuch, wie sinnvoll sich der Tag anfühlte, dann kann Maria deinen Soul-Wert zeigen.")
        XCTAssertEqual(component(empty.mind, "weekly")?.detail, "Noch kein Wochen-Check.")
        XCTAssertEqual(component(report([], weekly: [weekly(on: day(-1), fullWeekly)]).mind, "weekly")?.detail,
                       "Wochen-Check gestern: Ruhe 4, Energie 3, Fokus 5 (von 5)")

        // The numbers don't depend on the language.
        AppLanguage.chosen = .en
        let english = report(mixedDays, weekly: [weekly(on: day(-3), fullWeekly)],
                             settings: MindScoreSettings(dailyGoalMinutes: 15, hasGoals: true))
        XCTAssertEqual(english.mind.value, r.mind.value)
        XCTAssertEqual(english.soul.value, r.soul.value)
        XCTAssertEqual(english.mind.components.map(\.value), r.mind.components.map(\.value))
        XCTAssertEqual(component(english.mind, "mood")?.title, "Mood")
        XCTAssertEqual(component(english.soul, "meaning")?.detail, "Weekly check 5 of 5, 1 journal rating 4.0 of 5")
    }

    func testNumberTexts() {
        XCTAssertEqual(MindScoreEngine.Text.decimal(3.75), "3.8")
        XCTAssertEqual(MindScoreEngine.Text.decimal(-0.66), "-0.7")
        XCTAssertEqual(MindScoreEngine.Text.decimal(0), "0.0")
        XCTAssertEqual(MindScoreEngine.Text.signed(0.5), "+0.5")
        XCTAssertEqual(MindScoreEngine.Text.signed(-1), "-1.0")
        XCTAssertEqual(MindScoreEngine.Text.signed(0.01), "0.0")
        XCTAssertEqual(MindScoreEngine.Text.amount(15), "15")
        XCTAssertEqual(MindScoreEngine.Text.amount(7.5), "7.5")
        AppLanguage.chosen = .de
        XCTAssertEqual(MindScoreEngine.Text.decimal(3.75), "3,8")
        XCTAssertEqual(MindScoreEngine.Text.amount(12.5), "12,5")
    }
}

/// A small fixed-seed generator so shuffles are the same on every run (SplitMix64).
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
