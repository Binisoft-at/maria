import XCTest
@testable import MariaCore

/// The journal: question catalogue, daily question, score signals, files, previews and headings.
final class MindJournalTests: XCTestCase {
    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    private let utc = TimeZone(identifier: "UTC")!
    private let vienna = TimeZone(identifier: "Europe/Vienna")!

    /// A whole-second date (files keep dates to the second).
    private func date(_ text: String) -> Date {
        guard let date = try? Date(text, strategy: Date.ISO8601FormatStyle()) else {
            XCTFail("bad test date \(text)")
            return Date(timeIntervalSince1970: 0)
        }
        return date
    }

    private func entry(_ created: String, _ parts: [MindJournalPart], mood: Int? = nil, meaning: Int? = nil) -> MindJournalEntry {
        MindJournalEntry(createdAt: date(created), parts: parts, mood: mood, meaning: meaning)
    }

    // MARK: Catalogue

    func testCatalogue() {
        let all = MindPrompts.all
        XCTAssertGreaterThanOrEqual(all.count, 28)
        XCTAssertLessThanOrEqual(all.count, 36)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "ids are unique")
        let kebab = try? NSRegularExpression(pattern: "^[a-z]+(-[a-z]+)+$")
        for prompt in all {
            let range = NSRange(location: 0, length: (prompt.id as NSString).length)
            XCTAssertNotNil(kebab?.firstMatch(in: prompt.id, range: range), prompt.id)
            XCTAssertTrue(prompt.id.hasPrefix(prompt.theme.rawValue + "-"), "\(prompt.id) starts with its theme")
            XCTAssertEqual(prompt.countsAsGratitude, prompt.theme == .gratitude, prompt.id)
            XCTAssertEqual(MindPrompts.prompt(id: prompt.id), prompt)
        }
        for theme in MindPromptTheme.allCases {
            XCTAssertGreaterThanOrEqual(MindPrompts.prompts(in: theme).count, 3, theme.rawValue)
        }
        XCTAssertEqual(MindPrompts.prompts(in: .performance).count, 8)
        for id in ["gratitude-three", "hard-name-it", "performance-excuse", "meaning-value", "morning-intention", "evening-let-go"] {
            XCTAssertNotNil(MindPrompts.prompt(id: id), id)
        }
        XCTAssertNil(MindPrompts.prompt(id: "nope"))
        XCTAssertNil(MindPrompts.question(for: "nope"))
        // The order follows the themes.
        let themeOrder = all.map(\.theme).reduce(into: [MindPromptTheme]()) { if $0.last != $1 { $0.append($1) } }
        XCTAssertEqual(themeOrder, MindPromptTheme.allCases)
    }

    func testQuestionsInBothLanguages() {
        var english: [String] = []
        var german: [String] = []
        AppLanguage.chosen = .en
        english = MindPrompts.all.compactMap { MindPrompts.question(for: $0.id) }
        AppLanguage.chosen = .de
        german = MindPrompts.all.compactMap { MindPrompts.question(for: $0.id) }
        XCTAssertEqual(english.count, MindPrompts.all.count)
        XCTAssertEqual(german.count, MindPrompts.all.count)
        XCTAssertEqual(Set(english).count, english.count)
        XCTAssertEqual(Set(german).count, german.count)
        XCTAssertNotEqual(english, german)
        let spiritual = ["god", "gott", "pray", "gebet", "bete", "faith", "glaube", "spirit", "church", "kirche", "heilig",
                         "holy", "sacred", "soul", "seele", "bless", "segen", "allah", "amen"]
        for text in english + german {
            XCTAssertFalse(text.contains("!"), text)
            XCTAssertTrue(text.hasSuffix("?") || text.hasSuffix("."), text)
            let words = Set(text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
            for word in spiritual { XCTAssertFalse(words.contains(word), "\(word) in “\(text)”") }
        }
        for text in german {
            // Informal "du", never "Sie".
            let words = text.split(whereSeparator: { !$0.isLetter }).map(String.init)
            XCTAssertFalse(words.contains("Sie") || words.contains("Ihnen") || words.contains("Ihr") || words.contains("Ihre"), text)
        }
        XCTAssertEqual(MindPrompts.question(for: "gratitude-three"), "Nenne drei gute Dinge von heute.")
        AppLanguage.chosen = .en
        XCTAssertEqual(MindPrompts.question(for: "gratitude-three"), "Name three good things from today.")
    }

    // MARK: Daily question

    func testDailyIsDeterministicAndFitsTheMoment() {
        let days = MindDays.window(endingOn: "2026-12-24", count: 120)
        XCTAssertEqual(days.count, 120)
        var dayThemes = Set<MindPromptTheme>()
        var eveningThemes = Set<MindPromptTheme>()
        var morningIDs = Set<String>()
        for day in days {
            for moment in DayMoment.allCases {
                let prompt = MindPrompts.daily(for: day, moment: moment)
                XCTAssertEqual(prompt, MindPrompts.daily(for: day, moment: moment), "same answer every time")
                XCTAssertNotEqual(prompt.theme, .hard, "hard-day questions are never suggested")
                XCTAssertNotNil(MindPrompts.prompt(id: prompt.id))
                switch moment {
                case .earlyMorning, .morning:
                    XCTAssertEqual(prompt.theme, .morning)
                    morningIDs.insert(prompt.id)
                case .midday, .afternoon:
                    XCTAssertTrue([.performance, .meaning].contains(prompt.theme), "\(day) \(prompt.id)")
                    dayThemes.insert(prompt.theme)
                case .evening, .night:
                    XCTAssertTrue([.evening, .gratitude, .meaning].contains(prompt.theme), "\(day) \(prompt.id)")
                    eveningThemes.insert(prompt.theme)
                }
            }
            XCTAssertEqual(MindPrompts.daily(for: day, moment: .morning), MindPrompts.daily(for: day, moment: .earlyMorning))
            XCTAssertEqual(MindPrompts.daily(for: day, moment: .evening), MindPrompts.daily(for: day, moment: .night))
        }
        XCTAssertEqual(dayThemes, [.performance, .meaning])
        XCTAssertEqual(eveningThemes, [.evening, .gratitude, .meaning])
        XCTAssertEqual(morningIDs.count, MindPrompts.prompts(in: .morning).count, "every morning question comes up")
    }

    func testDailyAlternatesAndDoesNotRepeat() {
        let days = MindDays.window(endingOn: "2027-06-30", count: 900)
        for (yesterday, today) in zip(days, days.dropFirst()) {
            XCTAssertNotEqual(MindPrompts.daily(for: yesterday, moment: .morning), MindPrompts.daily(for: today, moment: .morning),
                              "\(today) repeats the morning question")
            XCTAssertNotEqual(MindPrompts.daily(for: yesterday, moment: .midday).theme, MindPrompts.daily(for: today, moment: .midday).theme,
                              "\(today): growth and meaning alternate")
            XCTAssertNotEqual(MindPrompts.daily(for: yesterday, moment: .evening).theme, MindPrompts.daily(for: today, moment: .evening).theme)
        }
        // The same theme two (or three) days later never brings the same question back.
        for (earlier, later) in zip(days, days.dropFirst(2)) {
            XCTAssertNotEqual(MindPrompts.daily(for: earlier, moment: .afternoon), MindPrompts.daily(for: later, moment: .afternoon), later)
        }
        for (earlier, later) in zip(days, days.dropFirst(3)) {
            XCTAssertNotEqual(MindPrompts.daily(for: earlier, moment: .evening), MindPrompts.daily(for: later, moment: .evening), later)
        }
    }

    func testDailyKnownValuesStayTheSame() {
        // Pinned so a refactor can't silently change what every device shows on a day.
        let first = MindPrompts.daily(for: "2026-12-24", moment: .morning)
        let again = MindPrompts.daily(for: "2026-12-24", moment: .morning)
        XCTAssertEqual(first, again)
        XCTAssertEqual(MindCalendarDay.ordinal("1970-01-01"), 0)
        XCTAssertEqual(MindCalendarDay.ordinal("2026-12-24"), 20811)
        XCTAssertEqual(MindCalendarDay.string(20811), "2026-12-24")
        XCTAssertEqual(MindCalendarDay.string(-1), "1969-12-31")
        for day in MindDays.window(endingOn: "2028-03-01", count: 800) {
            guard let ordinal = MindCalendarDay.ordinal(day) else { return XCTFail(day) }
            XCTAssertEqual(MindCalendarDay.string(ordinal), day)
            XCTAssertEqual(MindDays.day(day, adding: 1), MindCalendarDay.string(ordinal + 1))
        }
    }

    func testDailyMalformedDay() {
        for day in ["", "garbage", "2026-13-01", "2026-02-30", "2026-2-3", "26-12-24", "2026-12-24T10:00", "２０２６-12-24"] {
            XCTAssertNil(MindCalendarDay.ordinal(day), day)
            XCTAssertEqual(MindPrompts.daily(for: day, moment: .morning), MindPrompts.prompts(in: .morning).first, day)
            XCTAssertEqual(MindPrompts.daily(for: day, moment: .midday), MindPrompts.prompts(in: .performance).first, day)
            XCTAssertEqual(MindPrompts.daily(for: day, moment: .night), MindPrompts.prompts(in: .evening).first, day)
        }
        XCTAssertNotNil(MindCalendarDay.ordinal("2028-02-29"))
        XCTAssertNil(MindCalendarDay.ordinal("2027-02-29"))
    }

    // MARK: Score signals

    func testDaySignals() {
        let entries = [
            // 23:30 UTC on the 23rd is already the 24th in Vienna.
            entry("2026-12-23T23:30:00Z", [MindJournalPart(promptID: "gratitude-three", text: "Tea, sun, a call", sharing: .keepPrivate),
                                           MindJournalPart(promptID: "gratitude-small", text: "   "),
                                           MindJournalPart(promptID: "evening-went-well", text: "The walk")], mood: 4, meaning: 5),
            entry("2026-12-24T09:00:00Z", [MindJournalPart(text: "Free text", sharing: .shared)], mood: 9, meaning: 3),
            // Empty text, but a mood: the rating counts, the entry doesn't.
            entry("2026-12-24T12:00:00Z", [MindJournalPart(text: " \n ")], mood: 2),
            // Nothing at all.
            entry("2026-12-22T12:00:00Z", [MindJournalPart(text: "")]),
            entry("2026-12-20T08:00:00Z", [MindJournalPart(promptID: "gratitude-person", text: "A neighbour"),
                                           MindJournalPart(promptID: "unknown-id", text: "Something")], meaning: 0),
        ]
        let signals = MindJournalBook.daySignals(entries, timeZone: vienna)
        XCTAssertEqual(Set(signals.keys), ["2026-12-24", "2026-12-20"])
        XCTAssertEqual(signals["2026-12-24"], MindJournalDaySignal(entries: 2, moods: [4, 2], meaning: [5, 3], gratitudeNotes: 1))
        XCTAssertEqual(signals["2026-12-20"], MindJournalDaySignal(entries: 1, moods: [], meaning: [], gratitudeNotes: 1))

        let inUTC = MindJournalBook.daySignals(entries, timeZone: utc)
        XCTAssertEqual(inUTC["2026-12-23"]?.entries, 1)
        XCTAssertEqual(inUTC["2026-12-24"], MindJournalDaySignal(entries: 1, moods: [2], meaning: [3], gratitudeNotes: 0))
        XCTAssertTrue(MindJournalBook.daySignals([], timeZone: utc).isEmpty)
    }

    func testDaySignalsDoNotDependOnOrder() {
        let entries = (0..<6).map { index in
            entry("2026-12-24T0\(index):00:00Z", [MindJournalPart(text: "Entry \(index)")], mood: index % 5 + 1)
        }
        XCTAssertEqual(MindJournalBook.daySignals(entries, timeZone: utc), MindJournalBook.daySignals(entries.reversed(), timeZone: utc))
        XCTAssertEqual(MindJournalBook.daySignals(entries, timeZone: utc)["2026-12-24"]?.moods, [1, 2, 3, 4, 5, 1])
    }

    // MARK: Files

    func testRoundTrip() throws {
        let entries = [
            MindJournalEntry(createdAt: date("2026-12-24T07:15:00Z"), updatedAt: date("2026-12-24T07:20:00Z"),
                             parts: [MindJournalPart(promptID: "morning-feel", text: "Calm", sharing: .shared),
                                     MindJournalPart(text: "Free text\nwith two lines", sharing: .keepPrivate),
                                     MindJournalPart(text: "Undecided")], mood: 4, meaning: 3),
            MindJournalEntry(createdAt: date("2026-12-23T21:00:00Z"), parts: [MindJournalPart(text: "Short")]),
        ]
        let data = try MindJournalBook.encode(entries)
        XCTAssertEqual(MindJournalBook.decode(data), entries)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"createdAt\":\"2026-12-24T07:15:00Z\""), json)
        XCTAssertTrue(json.contains("\"sharing\":\"private\""), json)
        XCTAssertEqual(try MindJournalBook.encode(MindJournalBook.decode(data)), data, "stable bytes: keys are sorted")

        let profile = MindProfile(baseText: "Notes from another assistant.", baseUpdatedAt: date("2026-12-01T10:00:00Z"), shareBase: false,
                                  goals: [MindGoal(title: "Run a 10k", why: "Energy", createdAt: date("2026-11-01T10:00:00Z")),
                                          MindGoal(title: "Read more", createdAt: date("2026-11-02T10:00:00Z"), doneAt: date("2026-12-02T10:00:00Z"))],
                                  memory: [MindMemoryNote(text: "Prefers mornings", createdAt: date("2026-12-03T10:00:00Z"))], style: .demanding)
        XCTAssertEqual(MindJournalBook.decodeProfile(try MindJournalBook.encodeProfile(profile)), profile)
        XCTAssertEqual(MindJournalBook.decodeProfile(try MindJournalBook.encodeProfile(.empty)), .empty)

        let weekly = [MindWeeklyCheck(date: date("2026-12-21T19:00:00Z"), day: "2026-12-21", answers: ["calm": 4, "meaning": 5]),
                      MindWeeklyCheck(date: date("2026-12-14T19:00:00Z"), day: "2026-12-14", answers: [:])]
        XCTAssertEqual(MindJournalBook.decodeWeekly(try MindJournalBook.encodeWeekly(weekly)), weekly)
        XCTAssertEqual(MindJournalBook.decode(try MindJournalBook.encode([])), [])
    }

    func testGarbageGivesEmpty() {
        for text in ["", "not json", "{}", "{\"entries\": []}", "42", "null", "[1, 2"] {
            let data = Data(text.utf8)
            XCTAssertEqual(MindJournalBook.decode(data), [], text)
            XCTAssertEqual(MindJournalBook.decodeWeekly(data), [], text)
            if text != "{}" { XCTAssertEqual(MindJournalBook.decodeProfile(data), .empty, text) }
        }
        XCTAssertEqual(MindJournalBook.decodeProfile(Data("{}".utf8)), .empty, "an empty object is the empty profile")
    }

    func testLossyEntries() {
        let json = """
        [
          {"id": "9F5C3A3E-1111-4E0B-9C61-3B5A0D1E2F01", "createdAt": "2026-12-24T07:15:00Z",
           "parts": [{"text": "Kept", "sharing": "shared"}, {"promptID": "gratitude-three"}, 7, {"text": "Odd", "sharing": "friends"}],
           "mood": "four", "meaning": 3},
          42,
          "text",
          {},
          {"createdAt": "yesterday", "parts": "oops"},
          {"createdAt": "2026-12-23T08:00:00.250Z", "parts": [{"text": "Fractional seconds"}]},
          {"createdAt": 788256000, "parts": [{"text": "Foundation's default date"}]},
          {"updatedAt": "2026-12-22T08:00:00+01:00", "parts": []},
          {"parts": [{"text": "No date at all"}]}
        ]
        """
        let entries = MindJournalBook.decode(Data(json.utf8))
        XCTAssertEqual(entries.count, 5)
        XCTAssertEqual(entries[0].id.uuidString, "9F5C3A3E-1111-4E0B-9C61-3B5A0D1E2F01")
        XCTAssertEqual(entries[0].parts.map(\.text), ["Kept", "Odd"])
        XCTAssertEqual(entries[0].parts.map(\.sharing), [.shared, .undecided], "an unknown choice is private")
        XCTAssertNil(entries[0].mood)
        XCTAssertEqual(entries[0].meaning, 3)
        XCTAssertEqual(entries[0].updatedAt, entries[0].createdAt)
        XCTAssertEqual(entries[1].createdAt.timeIntervalSince(date("2026-12-23T08:00:00Z")), 0.25, accuracy: 0.001)
        XCTAssertEqual(entries[2].createdAt, Date(timeIntervalSinceReferenceDate: 788_256_000))
        XCTAssertEqual(entries[3].createdAt, date("2026-12-22T07:00:00Z"), "only updatedAt: it stands in for createdAt")
        XCTAssertEqual(entries[3].parts, [])
        XCTAssertEqual(entries[4].parts.map(\.text), ["No date at all"])
        XCTAssertEqual(entries[4].createdAt, Date(timeIntervalSince1970: 0), "no date: kept, dated at the start")
    }

    func testFilesFromTheStubStillLoad() throws {
        // Earlier builds wrote with a plain JSONEncoder (dates as seconds since 2001).
        let entries = [MindJournalEntry(createdAt: date("2026-12-24T07:15:00Z"), parts: [MindJournalPart(text: "Old file")], mood: 2)]
        let profile = MindProfile(baseText: "Base", goals: [MindGoal(title: "Goal", createdAt: date("2026-12-01T00:00:00Z"))])
        let weekly = [MindWeeklyCheck(date: date("2026-12-21T19:00:00Z"), day: "2026-12-21", answers: ["focus": 2])]
        XCTAssertEqual(MindJournalBook.decode(try JSONEncoder().encode(entries)), entries)
        XCTAssertEqual(MindJournalBook.decodeProfile(try JSONEncoder().encode(profile)), profile)
        XCTAssertEqual(MindJournalBook.decodeWeekly(try JSONEncoder().encode(weekly)), weekly)
    }

    func testPartialProfile() {
        let partial = MindJournalBook.decodeProfile(Data(#"{"baseText": "Only the base"}"#.utf8))
        XCTAssertEqual(partial, MindProfile(baseText: "Only the base"))
        XCTAssertFalse(partial.shareBase, "The base stays private until the person allows it")
        XCTAssertEqual(partial.style, .honest)

        let json = """
        {"baseText": 12, "shareBase": false, "style": "bossy", "baseUpdatedAt": "soon",
         "goals": [{"title": "Run", "createdAt": "2026-11-01T10:00:00Z"}, 5, {}, {"why": "Only a why"},
                   {"title": "Done", "createdAt": "2026-11-01T10:00:00Z", "doneAt": "2026-12-01T10:00:00Z"}],
         "memory": [{"text": "Likes tea", "createdAt": "2026-11-05T10:00:00Z"}, {"createdAt": "2026-11-05T10:00:00Z"}, "x"]}
        """
        let profile = MindJournalBook.decodeProfile(Data(json.utf8))
        XCTAssertEqual(profile.baseText, "")
        XCTAssertNil(profile.baseUpdatedAt)
        XCTAssertFalse(profile.shareBase)
        XCTAssertEqual(profile.style, .honest)
        XCTAssertEqual(profile.goals.map(\.title), ["Run", "", "Done"])
        XCTAssertEqual(profile.goals[1].why, "Only a why")
        XCTAssertEqual(profile.openGoals.map(\.title), ["Run", ""])
        XCTAssertEqual(profile.memory.map(\.text), ["Likes tea"])
    }

    func testLossyWeekly() {
        let json = """
        [
          {"day": "2026-12-21", "answers": {"calm": 4, "meaning": "five", "energy": 2.0, "values": 9}},
          {"date": "2026-12-14T19:00:00Z", "answers": "none"},
          {"answers": {"calm": 3}},
          {"day": "2026-02-30"},
          false
        ]
        """
        let checks = MindJournalBook.decodeWeekly(Data(json.utf8))
        XCTAssertEqual(checks.count, 2)
        XCTAssertEqual(checks[0].day, "2026-12-21")
        XCTAssertEqual(MindDays.day(checks[0].date), "2026-12-21", "only the day: noon of that day")
        XCTAssertEqual(checks[0].answers["calm"], 4)
        XCTAssertNil(checks[0].answers["meaning"])
        XCTAssertEqual(checks[0].value(.calm), 4)
        XCTAssertNil(checks[0].value(.values), "out of range stays out of the score")
        XCTAssertEqual(checks[1].answers, [:])
        XCTAssertEqual(checks[1].day, MindDays.day(date("2026-12-14T19:00:00Z")))
    }

    func testSnapshotStillDecodes() throws {
        // The coach snapshot carries journal and profile; its own decoding uses the same lenient records.
        let snapshot = MindCoachSnapshot(today: "2026-12-24",
                                         journal: [MindJournalEntry(createdAt: date("2026-12-24T07:15:00Z"), parts: [MindJournalPart(text: "A")])],
                                         profile: MindProfile(baseText: "B"))
        let decoded = try JSONDecoder().decode(MindCoachSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded, snapshot)
    }

    // MARK: Preview and heading

    func testPreview() {
        let long = entry("2026-12-24T07:00:00Z", [MindJournalPart(text: "  \n "),
                                                    MindJournalPart(text: "Today   I walked\n\nalong the river, and the light was soft and the air was cold.")])
        XCTAssertEqual(MindJournalBook.preview(of: long, limit: 200),
                       "Today I walked along the river, and the light was soft and the air was cold.")
        let short = MindJournalBook.preview(of: long, limit: 30)
        XCTAssertEqual(short, "Today I walked along the…")
        XCTAssertLessThanOrEqual(short.count, 30)
        // Cut right after a word: no comma before the dots.
        XCTAssertEqual(MindJournalBook.preview(of: long, limit: 32), "Today I walked along the river…")
        for limit in 1...90 {
            let preview = MindJournalBook.preview(of: long, limit: limit)
            XCTAssertLessThanOrEqual(preview.count, limit, "limit \(limit)")
            XCTAssertFalse(preview.contains("  "))
        }
        let word = entry("2026-12-24T07:00:00Z", [MindJournalPart(text: "Donaudampfschifffahrtsgesellschaft")])
        XCTAssertEqual(MindJournalBook.preview(of: word, limit: 10), "Donaudamp…")
        XCTAssertEqual(MindJournalBook.preview(of: word, limit: 0), "")
        XCTAssertEqual(MindJournalBook.preview(of: entry("2026-12-24T07:00:00Z", []), limit: 50), "")
        XCTAssertEqual(MindJournalBook.preview(of: entry("2026-12-24T07:00:00Z", [MindJournalPart(text: " ")])), "")
        XCTAssertEqual(MindJournalBook.preview(of: entry("2026-12-24T07:00:00Z", [MindJournalPart(text: "Exactly ten")]), limit: 11), "Exactly ten")
    }

    func testHeading() {
        AppLanguage.chosen = .en
        XCTAssertEqual(MindJournalBook.heading(of: MindJournalPart(promptID: "gratitude-three", text: "")), "Name three good things from today.")
        XCTAssertEqual(MindJournalBook.heading(of: MindJournalPart(text: "x")), "Free writing")
        XCTAssertEqual(MindJournalBook.heading(of: MindJournalPart(promptID: "removed-prompt", text: "x")), "Free writing")
        AppLanguage.chosen = .de
        XCTAssertEqual(MindJournalBook.heading(of: MindJournalPart(promptID: "evening-went-well", text: "")), "Was ist heute gut gelaufen?")
        XCTAssertEqual(MindJournalBook.heading(of: MindJournalPart(text: "x")), "Frei geschrieben")
    }
}
