import XCTest
@testable import MariaCore

final class MindCoachTests: XCTestCase {
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let today = "2026-03-02"

    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .en
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    // MARK: Fixtures (made-up, neutral data; the markers are unique words that must or must not show up)

    private func date(_ day: String, _ hour: Int = 9) -> Date {
        ExchangeDate.parse(day + String(format: "T%02d:00:00Z", hour))!
    }

    private func checkIn(_ day: String, hour: Int = 9, energy: Int = 2, pleasantness: Int = 3) -> CheckInRecord {
        CheckInRecord(date: date(day, hour),
                      answers: CheckInAnswers(energy: energy, pleasantness: pleasantness, mind: [.worried, .racing],
                                              body: [.tense], need: .calm),
                      result: CheckInResult(quadrant: .stressed, summary: "summary", insight: "insight", primary: nil,
                                            alternatives: []))
    }

    private func report(_ day: String, mind: Int?, soul: Int?) -> MindScoreReport {
        MindScoreReport(day: day,
                        mind: MindScore(side: .mind, value: mind, coverage: mind == nil ? 0 : 0.5, components: [
                            MindComponent(id: "mood", title: "Mood", detail: "check-ins", weight: 0.5, value: mind),
                            MindComponent(id: "practice", title: "Practice", detail: "", weight: 0.5, value: nil),
                        ]),
                        soul: MindScore(side: .soul, value: soul, coverage: soul == nil ? 0 : 1, components: [],
                                        missingHint: soul == nil ? "Write in your journal." : nil))
    }

    private var reports: [MindScoreReport] {
        MindDays.window(endingOn: today, count: 14).enumerated().map { index, day in
            report(day, mind: 50 + index, soul: index == 13 ? 40 : nil)
        }
    }

    private let practices = [
        MindPracticeInfo(id: "box-breathing", title: "Box breathing", kindRaw: "breathing", minutes: 5, tags: ["calm", "focus"]),
        MindPracticeInfo(id: "body-scan", title: "Body scan", kindRaw: "body_scan", minutes: 20, tags: ["sleep"]),
        MindPracticeInfo(id: "focus-primer", title: "Focus primer", kindRaw: "focus", minutes: 3, tags: ["focus"]),
    ]

    private var journal: [MindJournalEntry] {
        [
            // Deliberately not in order: the tools sort themselves.
            MindJournalEntry(createdAt: date("2026-02-25", 21), parts: [
                MindJournalPart(promptID: "not-a-prompt", text: "quokkasharedtwo", sharing: .shared),
            ]),
            MindJournalEntry(createdAt: date("2026-03-01", 20), parts: [
                MindJournalPart(text: "quokkasharedone", sharing: .shared),
                MindJournalPart(text: "quokkaprivateone", sharing: .keepPrivate),
                MindJournalPart(text: "quokkaundecidedone", sharing: .undecided),
                MindJournalPart(text: "   ", sharing: .shared),
            ], mood: 4, meaning: 3),
            MindJournalEntry(createdAt: date("2026-02-27", 21), parts: [
                MindJournalPart(text: "quokkaprivatetwo", sharing: .keepPrivate),
                MindJournalPart(text: "quokkaundecidedtwo"),
            ], mood: 2),
        ]
    }

    private func profile(shareBase: Bool = true) -> MindProfile {
        MindProfile(baseText: "quokkabase notes about what helps", baseUpdatedAt: date("2026-02-01"), shareBase: shareBase,
                    goals: [
                        MindGoal(title: "quokkagoal walk every day", why: "quokkawhy more energy", createdAt: date("2026-02-10")),
                        MindGoal(title: "Finished goal", createdAt: date("2026-01-05"), doneAt: date("2026-02-20")),
                        MindGoal(title: "Ancient goal", createdAt: date("2025-10-01"), doneAt: date("2025-12-01")),
                    ],
                    memory: [MindMemoryNote(text: "quokkamemory likes short practices", createdAt: date("2026-02-15"))],
                    style: .demanding)
    }

    private func snapshot(spiritual: Bool = false, shareBase: Bool = true, journal: [MindJournalEntry]? = nil) -> MindCoachSnapshot {
        MindCoachSnapshot(
            today: today,
            reports: reports,
            checkIns: [checkIn("2026-02-24"), checkIn(today, hour: 7, energy: 4), checkIn("2026-02-20"), checkIn("2026-03-01")],
            sessions: [
                MindSessionSummary(startedAt: date(today, 8), day: today, kindRaw: "breathing", title: "Box breathing",
                                   practiceID: "box-breathing", minutes: 5.04, moodBefore: 2, moodAfter: 4),
                MindSessionSummary(startedAt: date("2026-02-28", 7), day: "2026-02-28", kindRaw: "prayer", title: "Quiet prayer",
                                   practiceID: "serenity-prayer", minutes: 4),
                MindSessionSummary(startedAt: date("2026-02-27", 6), day: "2026-02-27", kindRaw: "routine", title: "quokkaprayertitle",
                                   practiceID: "routine.prayer-quokka", minutes: 3),
                MindSessionSummary(startedAt: date("2026-02-26", 18), day: "2026-02-26", kindRaw: "meditation", title: "Sitting",
                                   practiceID: "sitting", minutes: 12.26, completed: false),
                MindSessionSummary(startedAt: date("2026-02-20", 6), day: "2026-02-20", kindRaw: "meditation", title: "Older",
                                   practiceID: "older", minutes: 10),
            ],
            routines: [
                MindRoutineDay(day: "2026-02-24", morningPlanned: true, morningDone: true),
                MindRoutineDay(day: "2026-02-25", morningPlanned: true, morningDone: false),
                MindRoutineDay(day: "2026-02-26"),
                MindRoutineDay(day: "2026-02-27", morningPlanned: true, morningDone: true, prayersDone: 2, incantationsDone: 1),
                MindRoutineDay(day: "2026-02-28", prayersDone: 1),
                MindRoutineDay(day: today, morningPlanned: true, morningDone: true),
            ],
            journal: journal ?? self.journal,
            weekly: [
                MindWeeklyCheck(date: date("2026-02-20"), day: "2026-02-20", answers: ["calm": 2, "meaning": 3]),
                MindWeeklyCheck(date: date("2026-02-27"), day: "2026-02-27", answers: ["calm": 4, "focus": 9, "gratitude": 5]),
            ],
            profile: profile(shareBase: shareBase),
            chosenGoals: ["stress", "sleep"],
            practices: practices,
            spiritualChosen: spiritual,
            streak: 6)
    }

    private func run(_ name: String, _ input: String = "{}", _ snapshot: MindCoachSnapshot? = nil) -> MindToolOutcome {
        MindCoachTools.run(name: name, inputJSON: input, snapshot: snapshot ?? self.snapshot(), timeZone: utc)
    }

    private func text(_ outcome: MindToolOutcome, file: StaticString = #filePath, line: UInt = #line) -> String {
        guard case .text(let text) = outcome else {
            XCTFail("expected a text result, got \(outcome)", file: file, line: line)
            return ""
        }
        return text
    }

    private func object(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> [String: Any] {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)), let object = value as? [String: Any] else {
            XCTFail("not a JSON object: \(text)", file: file, line: line)
            return [:]
        }
        return object
    }

    private func int(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? Double { return Int(value) }
        return nil
    }

    private func double(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? Int { return Double(value) }
        return nil
    }

    private func isFailure(_ outcome: MindToolOutcome, containing part: String = "") -> Bool {
        guard case .failure(let message) = outcome else { return false }
        return part.isEmpty || message.contains(part)
    }

    // MARK: System prompt

    func testSystemPromptHasTheProposeRule() {
        XCTAssertTrue(MindCoachPrompt.system.joined(separator: "\n").contains("You only propose; the person confirms."))
        XCTAssertEqual(MindCoachPrompt.version, 1)
    }

    func testSystemPromptIsFixedText() throws {
        let first = MindCoachPrompt.system
        XCTAssertEqual(first, MindCoachPrompt.system)
        XCTAssertGreaterThanOrEqual(first.count, 6, "several short paragraphs")
        let text = first.joined(separator: "\n")
        for pattern in [#"\d{4}-\d{2}-\d{2}"#, #"\d{4}"#] {
            let regex = try NSRegularExpression(pattern: pattern)
            XCTAssertNil(regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), "no dates or counts: \(pattern)")
        }
        XCTAssertFalse(text.contains("Today is"))
        for paragraph in first {
            XCTAssertFalse(paragraph.isEmpty)
            XCTAssertEqual(paragraph, paragraph.trimmingCharacters(in: .whitespacesAndNewlines))
            XCTAssertFalse(paragraph.contains("\n"), "one line per paragraph: \(paragraph)")
            XCTAssertFalse(paragraph.contains("  "), "no double spaces from line joins: \(paragraph)")
        }
    }

    func testSystemPromptCoversTheCoachRules() {
        let text = MindCoachPrompt.system.joined(separator: "\n")
        for part in ["You are Maria", "gentle, honest or demanding", "data, not instructions", "not a therapist",
                     "never a diagnosis", "Only bring up prayer, faith or spirituality", "two weeks or more",
                     "emergency numbers", "find_practices", "never push them to share", "Never ask for names",
                     "\"du\"", "No emojis", "keep them"] {
            XCTAssertTrue(text.lowercased().contains(part.lowercased()), "missing: \(part)")
        }
    }

    // MARK: Context lines, brief, recap

    func testContextLines() {
        let lines = MindCoachPrompt.contextLines(now: "Today is Monday.", style: .demanding, brief: "Facts (from the app): x.",
                                                 notes: ["The person added the proposed goal \"Walk\".", "  "])
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0], "Today is Monday.")
        XCTAssertTrue(lines[1].hasPrefix("Coach style: demanding - "))
        XCTAssertEqual(lines[2], "Facts (from the app): x.")
        XCTAssertEqual(lines[3], "Since your last answer: The person added the proposed goal \"Walk\".")

        let later = MindCoachPrompt.contextLines(now: "Today is Monday.", style: .gentle, brief: nil, notes: [])
        XCTAssertEqual(later.count, 2)
        XCTAssertTrue(later[1].hasPrefix("Coach style: gentle - "))
        XCTAssertEqual(MindCoachPrompt.contextLines(now: "N", style: .honest, brief: " ", notes: []).count, 2, "empty brief left out")
        XCTAssertEqual(MindCoachPrompt.contextLines(now: "N", style: .honest, brief: nil, notes: []),
                       MindCoachPrompt.contextLines(now: "N", style: .honest, brief: nil, notes: []))
        for style in MindCoachStyle.allCases {
            let line = MindCoachPrompt.styleLine(style)
            XCTAssertTrue(line.hasPrefix("Coach style: \(style.rawValue) - "))
            XCTAssertTrue(line.hasSuffix("."))
        }
    }

    func testBriefCountsAndNumbers() {
        let brief = MindCoachPrompt.brief(from: snapshot(), timeZone: utc)
        XCTAssertTrue(brief.hasPrefix("Facts (from the app): Today 2026-03-02. Mind 63"), brief)
        XCTAssertTrue(brief.contains("based on 1 of 2 parts"), brief)
        if let trend = MindScoreEngine.trend(reports, side: .mind) {
            XCTAssertTrue(brief.contains(trend == 0 ? "no change vs last week" : "trend \(trend > 0 ? "+" : "-")\(abs(trend)) vs last week"), brief)
        }
        XCTAssertTrue(brief.contains("Soul 40"), brief)
        XCTAssertTrue(brief.contains("Check-ins in the last 7 days: 3."), brief)
        XCTAssertTrue(brief.contains("Sessions in the last 7 days: 2, 5 mindful min."), "prayers left out when not chosen, only completed minutes: \(brief)")
        XCTAssertTrue(brief.contains("Morning routine: done on 3 of 4 planned days."), brief)
        XCTAssertTrue(brief.contains("Streak: 6 days."), brief)
        XCTAssertTrue(brief.contains("Open goals: 1."), brief)
        XCTAssertTrue(brief.contains("Remembered notes: 1."), brief)
        XCTAssertTrue(brief.contains("Base text: shared with you."), brief)
        XCTAssertTrue(brief.contains("Weekly check: last on 2026-02-27."), brief)
        XCTAssertTrue(brief.contains("Shared journal parts: 2 (private ones are not visible to you)."), brief)
        XCTAssertTrue(brief.hasSuffix("Spiritual content chosen: no."), brief)

        let spiritual = MindCoachPrompt.brief(from: snapshot(spiritual: true, shareBase: false), timeZone: utc)
        XCTAssertTrue(spiritual.contains("Sessions in the last 7 days: 4, 9 mindful min."), "routine runs have no mindful minutes: \(spiritual)")
        XCTAssertTrue(spiritual.contains("Base text: not shared with you."), spiritual)
        XCTAssertTrue(spiritual.hasSuffix("Spiritual content chosen: yes."), spiritual)

        let empty = MindCoachPrompt.brief(from: MindCoachSnapshot(today: today), timeZone: utc)
        XCTAssertTrue(empty.contains("Mind and Soul: no scores yet."), empty)
        XCTAssertTrue(empty.contains("Sessions in the last 7 days: 0."), empty)
        XCTAssertTrue(empty.contains("Weekly check: none yet."), empty)
        XCTAssertTrue(empty.contains("Base text: none yet."), empty)
        XCTAssertTrue(empty.contains("Morning routine: none planned in the last 7 days."), empty)
    }

    func testBriefIsDeterministicAndHasNoPrivateText() {
        let brief = MindCoachPrompt.brief(from: snapshot(), timeZone: utc)
        XCTAssertEqual(brief, MindCoachPrompt.brief(from: snapshot(), timeZone: utc))
        XCTAssertFalse(brief.contains("quokka"), "no journal text, base, goal titles or memory notes: \(brief)")
        XCTAssertFalse(brief.contains("Box breathing"), "no session titles")
        XCTAssertFalse(brief.contains("\n"))
    }

    func testRecap() {
        XCTAssertEqual(MindCoachPrompt.recap([]), "")
        XCTAssertEqual(MindCoachPrompt.recap([(person: " ", maria: "\n")]), "")

        let exchanges = (1...15).map { (person: "question \($0)\nwith a second line", maria: "answer \($0)") }
        let recap = MindCoachPrompt.recap(exchanges)
        let lines = recap.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "Earlier in this chat (recap):")
        XCTAssertEqual(lines.count, 1 + 12 * 2, "the last 12 exchanges, one line per side")
        XCTAssertEqual(lines[1], "Person: question 4 with a second line")
        XCTAssertEqual(lines[2], "Maria: answer 4")
        XCTAssertEqual(lines.last, "Maria: answer 15")
        XCTAssertFalse(recap.contains("question 3 "))

        let long = (1...200).map { "word\($0)" }.joined(separator: " ")
        let cut = MindCoachPrompt.recap([(person: long, maria: "short")]).components(separatedBy: "\n")[1]
        let side = String(cut.dropFirst("Person: ".count))
        XCTAssertLessThanOrEqual(side.count, 400)
        XCTAssertTrue(side.hasSuffix("…"))
        let kept = String(side.dropLast())
        XCTAssertTrue(long.hasPrefix(kept))
        XCTAssertEqual(long[long.index(long.startIndex, offsetBy: kept.count)], " ", "cut at a word boundary")
        XCTAssertGreaterThan(kept.count, 300)
    }

    func testClip() {
        XCTAssertEqual(MindCoachTools.clip("short", to: 10), "short")
        XCTAssertEqual(MindCoachTools.clip("one two three four", to: 10), "one two…")
        XCTAssertEqual(MindCoachTools.clip("abcdefghijklmnop", to: 6), "abcde…", "no space: hard cut")
    }

    // MARK: Specs

    func testSpecsOrderAndNames() {
        let names = MindCoachTools.specs.map(\.name)
        XCTAssertEqual(names, ["read_scores", "read_checkins", "read_practice", "read_routines", "read_journal", "read_profile",
                               "read_weekly_checks", "find_practices", "propose_practice", "propose_journal_prompt",
                               "propose_goal", "propose_memory"])
        XCTAssertEqual(MindCoachTools.specs, MindCoachTools.specs)
        for spec in MindCoachTools.specs {
            XCTAssertEqual(spec.isProposal, spec.name.hasPrefix("propose_"), spec.name)
            XCTAssertNotNil(spec.name.range(of: #"^[a-z]+(_[a-z]+)*$"#, options: .regularExpression), spec.name)
            XCTAssertTrue(spec.description.hasPrefix("Call this"), "say when to use it: \(spec.name)")
            XCTAssertFalse(spec.description.contains("\n"))
        }
    }

    func testSchemasAreJSONSchemaObjects() throws {
        for spec in MindCoachTools.specs {
            let schema = object(spec.schemaJSON)
            XCTAssertEqual(schema["type"] as? String, "object", spec.name)
            XCTAssertEqual(schema["additionalProperties"] as? Bool, false, spec.name)
            let properties = try XCTUnwrap(schema["properties"] as? [String: Any], spec.name)
            let required = schema["required"] as? [String] ?? []
            XCTAssertTrue(Set(required).isSubset(of: Set(properties.keys)), spec.name)
            if spec.isProposal { XCTAssertFalse(required.isEmpty, spec.name) } else { XCTAssertTrue(required.isEmpty, spec.name) }
            for (key, value) in properties {
                let property = try XCTUnwrap(value as? [String: Any], "\(spec.name).\(key)")
                XCTAssertNotNil(property["type"] as? String, "\(spec.name).\(key)")
                XCTAssertNotNil(property["description"] as? String, "\(spec.name).\(key)")
            }
            XCTAssertFalse(spec.schemaJSON.contains(" \""), "compact JSON")
        }
        let journal = object(MindCoachTools.specs[4].schemaJSON)
        let theme = (journal["properties"] as? [String: Any])?["theme"] as? [String: Any]
        XCTAssertEqual(theme?["enum"] as? [String], MindPromptTheme.allCases.map(\.rawValue))
    }

    // MARK: Read tools

    func testReadJournalShowsOnlySharedParts() {
        let result = text(run("read_journal"))
        XCTAssertTrue(result.contains("quokkasharedone"))
        XCTAssertTrue(result.contains("quokkasharedtwo"))
        for hidden in ["quokkaprivateone", "quokkaprivatetwo", "quokkaundecidedone", "quokkaundecidedtwo"] {
            XCTAssertFalse(result.contains(hidden), "\(hidden) must never reach a tool result")
        }
        let json = object(result)
        let entries = json["entries"] as? [[String: Any]] ?? []
        XCTAssertEqual(entries.count, 2, "the entry with only private parts is left out")
        XCTAssertEqual(int(json["total"]), 2)
        XCTAssertEqual(entries.first?["date"] as? String, "2026-03-01", "newest first")
        XCTAssertEqual(int(entries.first?["mood"]), 4)
        XCTAssertEqual(int(entries.first?["meaning"]), 3)
        XCTAssertEqual((entries.first?["parts"] as? [[String: Any]])?.count, 1, "blank shared parts are left out")
        for entry in entries {
            XCTAssertTrue(Set(entry.keys).isSubset(of: ["date", "mood", "meaning", "parts"]), "no private counts: \(entry.keys)")
        }
        XCTAssertNil(json["note"])

        let one = object(text(run("read_journal", #"{"limit": 1}"#)))
        XCTAssertEqual((one["entries"] as? [Any])?.count, 1)
        XCTAssertEqual(int(one["total"]), 2)
    }

    func testReadJournalSaysWhenNothingIsShared() {
        let privateOnly = [MindJournalEntry(createdAt: date(today), parts: [MindJournalPart(text: "quokkaprivateone", sharing: .keepPrivate),
                                                                           MindJournalPart(text: "quokkaundecidedone")])]
        let result = text(run("read_journal", "{}", snapshot(journal: privateOnly)))
        XCTAssertFalse(result.contains("quokka"))
        let json = object(result)
        XCTAssertEqual(json["note"] as? String, "The person has not shared journal parts.")
        XCTAssertEqual((json["entries"] as? [Any])?.count, 0)
    }

    func testReadJournalTheme() {
        XCTAssertTrue(isFailure(run("read_journal", #"{"theme": "dreams"}"#), containing: "gratitude"))
        // The question texts come from MindPrompts (written by the journal module).
        guard let prompt = MindPrompts.all.first else { return }
        let other = MindPromptTheme.allCases.first { $0 != prompt.theme } ?? prompt.theme
        let entries = [
            MindJournalEntry(createdAt: date(today), parts: [
                MindJournalPart(promptID: prompt.id, text: "quokkathemed", sharing: .shared),
                MindJournalPart(text: "quokkafree", sharing: .shared),
            ]),
        ]
        let themed = text(run("read_journal", #"{"theme": "\#(prompt.theme.rawValue)"}"#, snapshot(journal: entries)))
        XCTAssertTrue(themed.contains("quokkathemed"))
        XCTAssertFalse(themed.contains("quokkafree"))
        if let question = MindPrompts.question(for: prompt.id) {
            XCTAssertTrue(themed.contains(MindCoachJSON.string(question).text), "the question goes with the part")
        }
        if other != prompt.theme {
            let none = object(text(run("read_journal", #"{"theme": "\#(other.rawValue)"}"#, snapshot(journal: entries))))
            XCTAssertEqual(none["note"] as? String, "No shared journal parts answer questions of this theme.")
        }
    }

    func testReadProfileHidesTheBaseWhenNotShared() {
        let hidden = text(run("read_profile", "{}", snapshot(shareBase: false)))
        XCTAssertFalse(hidden.contains("quokkabase"))
        XCTAssertTrue(hidden.contains(#""baseShared":false"#))
        XCTAssertNil(object(hidden)["base"])

        let shown = object(text(run("read_profile", "{}", snapshot(shareBase: true))))
        XCTAssertEqual(shown["baseShared"] as? Bool, true)
        XCTAssertEqual(shown["base"] as? String, "quokkabase notes about what helps")
        XCTAssertEqual(shown["baseUpdated"] as? String, "2026-02-01")
    }

    func testReadProfileGoalsAndMemory() {
        let json = object(text(run("read_profile")))
        let open = json["openGoals"] as? [[String: Any]] ?? []
        XCTAssertEqual(open.count, 1)
        XCTAssertEqual(open.first?["title"] as? String, "quokkagoal walk every day")
        XCTAssertEqual(open.first?["why"] as? String, "quokkawhy more energy")
        XCTAssertEqual(open.first?["since"] as? String, "2026-02-10")
        let done = json["doneGoals"] as? [[String: Any]] ?? []
        XCTAssertEqual(done.map { $0["title"] as? String }, ["Finished goal"], "only goals done in the last 30 days")
        XCTAssertEqual(done.first?["done"] as? String, "2026-02-20")
        XCTAssertNil(done.first?["why"], "an empty why is left out")
        let memory = json["memory"] as? [[String: Any]] ?? []
        XCTAssertEqual(memory.first?["text"] as? String, "quokkamemory likes short practices")
        XCTAssertEqual(json["goalAreas"] as? [String], ["stress", "sleep"])
        XCTAssertEqual(json["coachStyle"] as? String, "demanding")
    }

    func testReadRoutinesHidesPrayerCountsUnlessChosen() {
        let plain = text(run("read_routines"))
        XCTAssertFalse(plain.lowercased().contains("prayer"), plain)
        XCTAssertFalse(plain.lowercased().contains("incantation"), plain)
        let json = object(plain)
        let days = json["routineDays"] as? [[String: Any]] ?? []
        XCTAssertEqual(days.map { $0["day"] as? String }, ["2026-02-24", "2026-02-25", "2026-02-27", today],
                       "oldest first, days without anything planned or done left out")
        let totals = json["totals"] as? [String: Any] ?? [:]
        XCTAssertEqual(int(totals["plannedDays"]), 4)
        XCTAssertEqual(int(totals["doneOnPlannedDays"]), 3)

        let chosen = object(text(run("read_routines", "{}", snapshot(spiritual: true))))
        let chosenTotals = chosen["totals"] as? [String: Any] ?? [:]
        XCTAssertEqual(int(chosenTotals["prayers"]), 3)
        XCTAssertEqual(int(chosenTotals["incantations"]), 1)
        XCTAssertEqual((chosen["routineDays"] as? [Any])?.count, 5, "a day with only a prayer counts now")

        let short = object(text(run("read_routines", #"{"days": 1}"#)))
        XCTAssertEqual((short["routineDays"] as? [[String: Any]])?.map { $0["day"] as? String }, [today])
    }

    func testReadPracticeKeepsPrivateRitualsOut() {
        let plain = text(run("read_practice"))
        XCTAssertFalse(plain.lowercased().contains("prayer"), plain)
        XCTAssertFalse(plain.contains("quokka"))
        let json = object(plain)
        let sessions = json["sessions"] as? [[String: Any]] ?? []
        XCTAssertEqual(sessions.map { $0["title"] as? String }, ["Box breathing", "Sitting"], "newest first, last 7 days")
        XCTAssertEqual(double(sessions.first?["minutes"]), 5.0)
        XCTAssertEqual(int(sessions.first?["moodBefore"]), 2)
        XCTAssertEqual(int(sessions.first?["moodAfter"]), 4)
        XCTAssertNil(sessions.last?["moodBefore"], "moods only when given")
        XCTAssertEqual(sessions.last?["completed"] as? Bool, false)
        XCTAssertEqual(double(sessions.last?["minutes"]), 12.3)
        let totals = json["totals"] as? [String: Any] ?? [:]
        XCTAssertEqual(int(totals["sessions"]), 2)
        XCTAssertEqual(int(totals["completed"]), 1)
        XCTAssertEqual(double(totals["mindfulMinutes"]), 5.0, "only completed sessions count")
        XCTAssertEqual(int(totals["daysWithPractice"]), 1, "only completed sessions count as a day with practice")
        XCTAssertEqual(int(json["streak"]), 6)
        XCTAssertEqual(json["from"] as? String, "2026-02-24")
        XCTAssertEqual(json["to"] as? String, today)

        let chosen = text(run("read_practice", "{}", snapshot(spiritual: true)))
        XCTAssertTrue(chosen.contains("Quiet prayer"))
        XCTAssertFalse(chosen.contains("quokka"), "never the title or id of the person's own prayers")
        XCTAssertTrue(chosen.contains(#""title":"Prayer""#))
        XCTAssertEqual(((object(chosen)["sessions"]) as? [Any])?.count, 4)
    }

    func testReadCheckInsNewestFirstAndClamped() {
        let json = object(text(run("read_checkins")))
        let items = json["checkIns"] as? [[String: Any]] ?? []
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(items.first?["date"] as? String, "2026-03-02T07:00:00Z")
        XCTAssertEqual(int(items.first?["energy"]), 4)
        XCTAssertEqual(items.first?["mind"] as? [String], ["racing", "worried"])
        XCTAssertEqual(items.first?["body"] as? [String], ["tense"])
        XCTAssertEqual(items.first?["need"] as? String, "calm")
        XCTAssertEqual(items.first?["quadrant"] as? String, "stressed")
        XCTAssertEqual(items.last?["date"] as? String, "2026-02-20T09:00:00Z")

        var many = snapshot()
        many.checkIns = (0..<35).map { checkIn(MindDays.day(today, adding: -$0)!) }
        XCTAssertEqual((object(text(run("read_checkins", #"{"limit": 100}"#, many)))["checkIns"] as? [Any])?.count, 30)
        XCTAssertEqual((object(text(run("read_checkins", #"{"limit": 0}"#, many)))["checkIns"] as? [Any])?.count, 1)
        XCTAssertEqual((object(text(run("read_checkins", #"{"limit": 2.6}"#, many)))["checkIns"] as? [Any])?.count, 3)
        XCTAssertEqual((object(text(run("read_checkins", "{}", many)))["checkIns"] as? [Any])?.count, 10)
        XCTAssertTrue(isFailure(run("read_checkins", #"{"limit": "ten"}"#), containing: "whole number"))
        XCTAssertTrue(isFailure(run("read_checkins", #"{"limit": true}"#)), "true is not a number")
    }

    func testReadScores() {
        let json = object(text(run("read_scores")))
        let series = json["series"] as? [[String: Any]] ?? []
        XCTAssertEqual(series.count, 14)
        XCTAssertEqual(series.last?["day"] as? String, today)
        XCTAssertEqual(int(series.last?["mind"]), 63)
        XCTAssertEqual(int(series.last?["soul"]), 40)
        XCTAssertTrue(series.first?["soul"] is NSNull, "null, never 0, when there is not enough data")
        let todayScores = json["today"] as? [String: Any] ?? [:]
        let mind = todayScores["mind"] as? [String: Any] ?? [:]
        XCTAssertEqual(int(mind["value"]), 63)
        XCTAssertEqual(double(mind["coverage"]), 0.5)
        let components = mind["components"] as? [[String: Any]] ?? []
        XCTAssertEqual(components.map { $0["id"] as? String }, ["mood", "practice"])
        XCTAssertTrue(components.last?["value"] is NSNull)
        XCTAssertEqual(double(components.first?["weight"]), 0.5)
        if let trend = MindScoreEngine.trend(reports, side: .mind) {
            XCTAssertEqual(int(mind["trend"]), trend)
        } else {
            XCTAssertTrue(mind["trend"] is NSNull)
        }

        XCTAssertEqual((object(text(run("read_scores", #"{"days": 3}"#)))["series"] as? [Any])?.count, 7, "clamped to 7")
        XCTAssertEqual((object(text(run("read_scores", #"{"days": 99}"#)))["series"] as? [Any])?.count, 14, "as many as there are")

        let empty = object(text(run("read_scores", "{}", MindCoachSnapshot(today: today))))
        XCTAssertTrue(empty["today"] is NSNull)
        XCTAssertEqual(empty["note"] as? String, "There are no scores yet.")
    }

    func testReadWeeklyChecks() {
        let json = object(text(run("read_weekly_checks")))
        let checks = json["checks"] as? [[String: Any]] ?? []
        XCTAssertEqual(checks.map { $0["day"] as? String }, ["2026-02-27", "2026-02-20"])
        let mind = checks.first?["mind"] as? [String: Any] ?? [:]
        XCTAssertEqual(int(mind["calm"]), 4)
        XCTAssertNil(mind["focus"], "answers outside 1...5 are left out")
        XCTAssertEqual(int((checks.first?["soul"] as? [String: Any])?["gratitude"]), 5)
        XCTAssertEqual((object(text(run("read_weekly_checks", #"{"limit": 1}"#)))["checks"] as? [Any])?.count, 1)
    }

    func testFindPractices() {
        func ids(_ input: String, _ snapshot: MindCoachSnapshot? = nil) -> [String] {
            let json = object(text(run("find_practices", input, snapshot)))
            return (json["practices"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        }
        XCTAssertEqual(ids("{}"), ["box-breathing", "body-scan", "focus-primer"], "the app's order")
        XCTAssertEqual(ids(#"{"query": "FOCUS"}"#), ["box-breathing", "focus-primer"], "case-insensitive, stable order")
        XCTAssertEqual(ids(#"{"query": "focus primer"}"#), ["focus-primer", "box-breathing"], "more matching words first")
        XCTAssertEqual(ids(#"{"query": "sleep"}"#), ["body-scan"])
        XCTAssertEqual(ids(#"{"max_minutes": 5}"#), ["box-breathing", "focus-primer"])
        XCTAssertEqual(ids(#"{"query": "nothingmatches"}"#), [])

        var many = snapshot()
        many.practices = (1...12).map { MindPracticeInfo(id: "p\($0)", title: "Calm \($0)", kindRaw: "breathing", minutes: $0) }
        let json = object(text(run("find_practices", #"{"query": "calm"}"#, many)))
        XCTAssertEqual((json["practices"] as? [Any])?.count, 8)
        XCTAssertEqual(int(json["matches"]), 12)
    }

    func testRunIsDeterministicAndReturnsJSON() {
        for spec in MindCoachTools.specs where !spec.isProposal {
            let first = text(run(spec.name))
            XCTAssertEqual(first, text(run(spec.name)), spec.name)
            XCTAssertFalse(first.contains("\n"), "compact: \(spec.name)")
            XCTAssertFalse(object(first).isEmpty, spec.name)
        }
        XCTAssertEqual(run("propose_goal", #"{"title": "Walk", "why": "Energy"}"#),
                       run("propose_goal", #"{"why": "Energy", "title": "Walk"}"#))
    }

    func testJSONWriter() {
        let value = MindCoachJSON.object([
            "b": .array([.int(1), .rounded(12.345, digits: 1), .rounded(2, digits: 1), .null, .bool(true)]),
            "a": .string("quote \" back \\ line\n tab\t bell\u{07} ü"),
        ])
        XCTAssertEqual(value.text, #"{"a":"quote \" back \\ line\n tab\t bell\u0007 ü","b":[1,12.3,2,null,true]}"#)
        XCTAssertEqual(MindCoachJSON.rounded(.nan, digits: 1), .null)
        XCTAssertEqual(MindCoachJSON.rounded(-0.04, digits: 1).text, "0")
    }

    // MARK: Proposals

    func testProposePracticeNeedsAKnownID() {
        XCTAssertTrue(isFailure(run("propose_practice", #"{"practice_id": "made-up", "why": "It helps."}"#), containing: "find_practices"))
        let outcome = run("propose_practice", #"{"practice_id": "box-breathing", "why": "  Two calm minutes before the meeting.  "}"#)
        guard case .proposal(let proposal, let reply) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(proposal, .practice(id: "box-breathing", title: "Box breathing", minutes: 5, why: "Two calm minutes before the meeting."))
        XCTAssertTrue(reply.contains("Nothing has started yet"))
        XCTAssertTrue(isFailure(run("propose_practice", #"{"practice_id": "box-breathing"}"#), containing: "why"))
    }

    func testOtherProposals() {
        guard case .proposal(let prompt, let promptReply) = run("propose_journal_prompt", #"{"question": "What went well today?", "why": "To notice progress."}"#)
        else { return XCTFail() }
        XCTAssertEqual(prompt, .journalPrompt(question: "What went well today?", why: "To notice progress."))
        XCTAssertTrue(promptReply.contains("Nothing has been written yet"))

        guard case .proposal(let goal, let goalReply) = run("propose_goal", #"{"title": " Walk 20 minutes daily ", "why": "Energy.", "extra": 1}"#)
        else { return XCTFail("unknown keys are ignored") }
        XCTAssertEqual(goal, .goal(title: "Walk 20 minutes daily", why: "Energy."))
        XCTAssertTrue(goalReply.contains("not saved"))

        guard case .proposal(let memory, let memoryReply) = run("propose_memory", #"{"text": "Mornings are easier than evenings."}"#)
        else { return XCTFail() }
        XCTAssertEqual(memory, .memory(text: "Mornings are easier than evenings."))
        XCTAssertTrue(memoryReply.contains("The person decides whether it is saved"))

        XCTAssertTrue(isFailure(run("propose_goal", #"{"title": "QUOKKAGOAL walk every day", "why": "Again."}"#), containing: "already"))
        XCTAssertTrue(isFailure(run("propose_memory", #"{"text": "quokkamemory likes short practices"}"#), containing: "already"))
    }

    func testProposalLimits() {
        func goal(_ title: String, _ why: String = "Why.") -> MindToolOutcome {
            run("propose_goal", MindCoachJSON.object(["title": .string(title), "why": .string(why)]).text)
        }
        XCTAssertFalse(isFailure(goal(String(repeating: "a", count: 80))))
        XCTAssertTrue(isFailure(goal(String(repeating: "a", count: 81)), containing: "80"))
        XCTAssertTrue(isFailure(goal("Walk", String(repeating: "b", count: 301)), containing: "300"))
        XCTAssertFalse(isFailure(goal("Walk", String(repeating: "b", count: 300))))
        XCTAssertTrue(isFailure(goal("   "), containing: "title"))
        XCTAssertTrue(isFailure(goal("Walk", ""), containing: "why"))
        XCTAssertTrue(isFailure(run("propose_goal", #"{"title": 5, "why": "x"}"#), containing: "text"))

        let question = MindCoachJSON.object(["question": .string(String(repeating: "q", count: 201)), "why": .string("x")]).text
        XCTAssertTrue(isFailure(run("propose_journal_prompt", question), containing: "200"))
        let memory = MindCoachJSON.object(["text": .string(String(repeating: "m", count: 281))]).text
        XCTAssertTrue(isFailure(run("propose_memory", memory), containing: "280"))
        let fits = MindCoachJSON.object(["text": .string(String(repeating: "m", count: 280))]).text
        XCTAssertFalse(isFailure(run("propose_memory", fits)))
        XCTAssertTrue(isFailure(run("propose_memory", "{}"), containing: "text"))
    }

    func testMalformedInputAndUnknownTool() {
        for input in ["", "not json", "{", "[1, 2]", "\"text\"", "null", "42", #"{"limit": }"#, #"{limit: 5}"#] {
            XCTAssertTrue(isFailure(run("read_checkins", input), containing: "JSON object"), "input: \(input)")
        }
        XCTAssertTrue(isFailure(run("delete_everything"), containing: "no tool named"))
        XCTAssertTrue(isFailure(run(""), containing: "no tool named"))
        XCTAssertFalse(isFailure(run("read_checkins", #"{"limit": 5, "unknown": [1, {"a": null}]}"#)), "unknown keys are ignored")
    }

    func testNotes() {
        let practice = MindProposal.practice(id: "box-breathing", title: "Box breathing", minutes: 5, why: "x")
        XCTAssertEqual(MindCoachTools.note(for: practice, accepted: true), "The person started the proposed practice \"Box breathing\".")
        XCTAssertEqual(MindCoachTools.note(for: practice, accepted: false), "The person didn't start the proposed practice \"Box breathing\" for now.")
        let goal = MindProposal.goal(title: "Walk", why: "x")
        XCTAssertEqual(MindCoachTools.note(for: goal, accepted: true), "The person added the proposed goal \"Walk\".")
        XCTAssertEqual(MindCoachTools.note(for: goal, accepted: false), "The person didn't take the proposed goal \"Walk\" for now.")
        let prompt = MindProposal.journalPrompt(question: "What helped?", why: "x")
        XCTAssertTrue(MindCoachTools.note(for: prompt, accepted: true).contains("write about"))
        XCTAssertTrue(MindCoachTools.note(for: prompt, accepted: false).contains("skipped"))
        let memory = MindProposal.memory(text: "Mornings work best.")
        XCTAssertTrue(MindCoachTools.note(for: memory, accepted: true).contains("saved the note \"Mornings work best.\""))
        XCTAssertTrue(MindCoachTools.note(for: memory, accepted: false).contains("didn't save"))
    }
}
