import Foundation

// The writing journal: the question catalogue, the daily question, what the journal adds to the score, and the
// device-only files (journal, profile, weekly checks). Plain Foundation, tested on Linux.

/// The journal's questions, in the app language.
///
/// Ids are stable: entries store them, so an id is never renamed or reused. The catalogue holds no spiritual or
/// religious questions – spiritual content is only proposed when the person chose it, never from here.
public enum MindPrompts {
    /// Every prompt, in a fixed order (by theme, as `MindPromptTheme.allCases`).
    public static var all: [MindPrompt] { catalogPrompts }

    public static func prompt(id: String) -> MindPrompt? { byID[id]?.prompt }

    /// The question text of a prompt id; nil for an unknown id.
    public static func question(for id: String) -> String? {
        guard let entry = byID[id] else { return nil }
        return tr(entry.en, entry.de)
    }

    public static func prompts(in theme: MindPromptTheme) -> [MindPrompt] { all.filter { $0.theme == theme } }

    /// The suggested question for a day and moment. Deterministic: the same on every device and every launch.
    ///
    /// Mornings ask a morning question. Midday and afternoon alternate day by day between growth and meaning,
    /// evenings and nights between the evening review, gratitude and meaning. "Hard days" questions are never
    /// suggested on their own – the person picks them. Within a theme the day's question comes from a stable hash
    /// of the day, and the same question doesn't come back the next time the theme is due.
    /// A malformed day gives the first question of the moment's first theme.
    public static func daily(for day: String, moment: DayMoment) -> MindPrompt {
        let themes: [MindPromptTheme]
        let slot: String
        switch moment {
        case .earlyMorning, .morning:
            themes = [.morning]
            slot = "morning"
        case .midday, .afternoon:
            themes = [.performance, .meaning]
            slot = "day"
        case .evening, .night:
            themes = [.evening, .gratitude, .meaning]
            slot = "evening"
        }
        let fallback = prompts(in: themes[0]).first ?? catalogPrompts[0]
        guard let ordinal = MindCalendarDay.ordinal(day) else { return fallback }
        let count = themes.count
        let list = prompts(in: themes[positiveModulo(ordinal, count)])
        guard !list.isEmpty else { return fallback }

        // Walk the theme's last appearances in order, so the pick never repeats the one before it. Starting a few
        // appearances back is enough: two walks agree as soon as one day's hash differs from both of their picks.
        var pick: Int?
        for step in stride(from: dailyLookBack, through: 0, by: -1) {
            let earlier = ordinal - step * count
            let raw = Int(fnv1a(MindCalendarDay.string(earlier) + "|" + slot) % UInt64(list.count))
            pick = raw == pick ? (raw + 1) % list.count : raw
        }
        return list[pick ?? 0]
    }

    // MARK: Catalogue

    private struct Entry: Sendable {
        let prompt: MindPrompt
        let en: String
        let de: String

        init(_ id: String, _ theme: MindPromptTheme, _ en: String, _ de: String) {
            prompt = MindPrompt(id: id, theme: theme, countsAsGratitude: theme == .gratitude)
            self.en = en
            self.de = de
        }
    }

    private static let catalogue: [Entry] = [
        // Hard days: name it, find a little help, be kind to yourself, one small step.
        Entry("hard-name-it", .hard,
              "What feels heavy right now? Put it into a few words.",
              "Was fühlt sich gerade schwer an? Fass es in ein paar Worte."),
        Entry("hard-help-little", .hard,
              "What would help you a little today, even if it is small?",
              "Was würde dir heute ein bisschen helfen, auch wenn es klein ist?"),
        Entry("hard-kind-words", .hard,
              "What would you say to a good friend in your place?",
              "Was würdest du einer guten Freundin oder einem guten Freund an deiner Stelle sagen?"),
        Entry("hard-in-your-hands", .hard,
              "Which part of this is in your hands, and which part is not?",
              "Welcher Teil davon liegt in deiner Hand, und welcher nicht?"),
        Entry("hard-one-step", .hard,
              "What is one small step you could take in the next hour?",
              "Was ist ein kleiner Schritt, den du in der nächsten Stunde gehen könntest?"),
        Entry("hard-reach-out", .hard,
              "Who could you tell how you are really doing?",
              "Wem könntest du erzählen, wie es dir wirklich geht?"),

        // Growth and goals: honest like a good coach.
        Entry("performance-win", .performance,
              "What was your win today, big or small?",
              "Was ist dir heute gelungen, ob groß oder klein?"),
        Entry("performance-energy", .performance,
              "What cost you energy today, and what gave you energy?",
              "Was hat dich heute Energie gekostet, und was hat dir Energie gegeben?"),
        Entry("performance-learned", .performance,
              "What did you learn today?",
              "Was hast du heute gelernt?"),
        Entry("performance-tomorrow-one", .performance,
              "What is the one thing you want to get done tomorrow?",
              "Was ist die eine Sache, die du morgen erledigen willst?"),
        Entry("performance-held-back", .performance,
              "Where did you hold back today, and what stopped you?",
              "Wo hast du dich heute zurückgehalten, und was hat dich gebremst?"),
        Entry("performance-excuse", .performance,
              "Which excuse did you use today? What was behind it?",
              "Welche Ausrede hast du heute benutzt? Was steckte dahinter?"),
        Entry("performance-coach", .performance,
              "What would a good coach tell you about this week?",
              "Was würde dir ein guter Coach über diese Woche sagen?"),
        Entry("performance-kept-going", .performance,
              "Where did you keep going today, even though it was hard?",
              "Wo bist du heute drangeblieben, obwohl es schwer war?"),

        // Gratitude: every answer counts as a gratitude note for Soul.
        Entry("gratitude-three", .gratitude,
              "Name three good things from today.",
              "Nenne drei gute Dinge von heute."),
        Entry("gratitude-person", .gratitude,
              "Who are you grateful for today, and why?",
              "Für wen bist du heute dankbar, und warum?"),
        Entry("gratitude-small", .gratitude,
              "What small thing made your day a little better?",
              "Welche Kleinigkeit hat deinen Tag ein bisschen besser gemacht?"),
        Entry("gratitude-taken-for-granted", .gratitude,
              "What do you usually take for granted that you are grateful for today?",
              "Was nimmst du sonst als selbstverständlich hin, wofür du heute dankbar bist?"),

        // Meaning and values.
        Entry("meaning-today", .meaning,
              "What felt meaningful today?",
              "Was hat sich heute sinnvoll angefühlt?"),
        Entry("meaning-value", .meaning,
              "Which of your values did you live today?",
              "Welchen deiner Werte hast du heute gelebt?"),
        Entry("meaning-remembered", .meaning,
              "What do you want to be remembered for?",
              "Wofür möchtest du in Erinnerung bleiben?"),
        Entry("meaning-connection", .meaning,
              "When did you feel connected to someone today?",
              "Wann hast du dich heute mit jemandem verbunden gefühlt?"),
        Entry("meaning-helped", .meaning,
              "Who did you help today, even a little?",
              "Wem hast du heute geholfen, und sei es nur ein bisschen?"),

        // Morning.
        Entry("morning-intention", .morning,
              "What do you set out to do today?",
              "Was nimmst du dir für heute vor?"),
        Entry("morning-feel", .morning,
              "How do you want to feel today?",
              "Wie möchtest du dich heute fühlen?"),
        Entry("morning-one-thing", .morning,
              "What is the one thing that matters most today?",
              "Was ist heute die eine Sache, die am meisten zählt?"),
        Entry("morning-look-forward", .morning,
              "What are you looking forward to today?",
              "Worauf freust du dich heute?"),

        // Evening review.
        Entry("evening-went-well", .evening,
              "What went well today?",
              "Was ist heute gut gelaufen?"),
        Entry("evening-let-go", .evening,
              "What do you want to let go of tonight?",
              "Was möchtest du heute Abend loslassen?"),
        Entry("evening-take-along", .evening,
              "What do you take with you into tomorrow?",
              "Was nimmst du mit in den morgigen Tag?"),
        Entry("evening-differently", .evening,
              "What would you do differently next time?",
              "Was würdest du beim nächsten Mal anders machen?"),
    ]

    private static let catalogPrompts: [MindPrompt] = catalogue.map(\.prompt)

    private static let byID: [String: Entry] = Dictionary(catalogue.map { ($0.prompt.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// How many earlier appearances of a theme `daily` looks at.
    private static let dailyLookBack = 12

    private static func positiveModulo(_ value: Int, _ divisor: Int) -> Int {
        let rest = value % divisor
        return rest < 0 ? rest + divisor : rest
    }

    /// FNV-1a (64 bit) over UTF-8: the same on every device and launch (`hashValue` is randomised per process).
    private static func fnv1a(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

/// "yyyy-MM-dd" ↔ a running day number (days since 1970-01-01), proleptic Gregorian, no time zones involved.
enum MindCalendarDay {
    /// Nil unless `day` is exactly "yyyy-MM-dd" and a real date.
    static func ordinal(_ day: String) -> Int? {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false)
        guard day.utf8.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let dayOfMonth = Int(parts[2]),
              (1...12).contains(month), dayOfMonth >= 1, dayOfMonth <= daysIn(month: month, year: year) else { return nil }
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shiftedMonth = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + dayOfMonth - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The "yyyy-MM-dd" of a day number.
    static func string(_ ordinal: Int) -> String {
        // Howard Hinnant's civil_from_days.
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return pad(year, 4) + "-" + pad(month, 2) + "-" + pad(day, 2)
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(abs(value))
        return (value < 0 ? "-" : "") + String(repeating: "0", count: max(0, width - text.count)) + text
    }
}

/// What the journal adds to one day's score input.
public struct MindJournalDaySignal: Equatable, Sendable {
    public var entries: Int
    public var moods: [Int]
    public var meaning: [Int]
    public var gratitudeNotes: Int

    public init(entries: Int = 0, moods: [Int] = [], meaning: [Int] = [], gratitudeNotes: Int = 0) {
        self.entries = entries
        self.moods = moods
        self.meaning = meaning
        self.gratitudeNotes = gratitudeNotes
    }
}

/// Reading and writing the device-only Mind files, lossy so one broken record never loses the rest.
///
/// Files are JSON with sorted keys and ISO-8601 dates (to the second). Reading also takes fractional seconds and
/// the plain numbers Foundation writes by default, so files from any earlier build still load.
public enum MindJournalBook {
    public static func encode(_ entries: [MindJournalEntry]) throws -> Data { try encoder().encode(entries) }

    /// Every readable entry; a broken one is skipped. Not a JSON list at all → empty.
    public static func decode(_ data: Data) -> [MindJournalEntry] { list(MindJournalEntry.self, from: data) }

    public static func encodeProfile(_ profile: MindProfile) throws -> Data { try encoder().encode(profile) }

    /// The profile; missing fields get their defaults, broken goals and notes are skipped. Not a profile → `.empty`.
    public static func decodeProfile(_ data: Data) -> MindProfile {
        (try? decoder().decode(MindProfile.self, from: data)) ?? .empty
    }

    public static func encodeWeekly(_ checks: [MindWeeklyCheck]) throws -> Data { try encoder().encode(checks) }

    public static func decodeWeekly(_ data: Data) -> [MindWeeklyCheck] { list(MindWeeklyCheck.self, from: data) }

    /// Per day "yyyy-MM-dd" (the day `createdAt` falls on in `timeZone`): what the entries of that day add to the
    /// score. Entries counts entries with text; moods and meaning take ratings within 1…5; gratitude notes count the
    /// parts with text that answer a gratitude prompt. Private parts count too: only numbers leave this function.
    /// Days without any of these are left out.
    public static func daySignals(_ entries: [MindJournalEntry], timeZone: TimeZone = .current) -> [String: MindJournalDaySignal] {
        var result: [String: MindJournalDaySignal] = [:]
        let ordered = entries.sorted {
            $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id.uuidString < $1.id.uuidString
        }
        for entry in ordered {
            let hasText = !entry.isEmpty
            let mood = entry.mood.flatMap { (1...5).contains($0) ? $0 : nil }
            let meaning = entry.meaning.flatMap { (1...5).contains($0) ? $0 : nil }
            let gratitude = entry.parts.filter { part in
                hasWords(part.text) && part.promptID.flatMap(MindPrompts.prompt(id:))?.countsAsGratitude == true
            }.count
            guard hasText || mood != nil || meaning != nil || gratitude > 0 else { continue }
            let day = entry.day(timeZone: timeZone)
            var signal = result[day] ?? MindJournalDaySignal()
            if hasText { signal.entries += 1 }
            if let mood { signal.moods.append(mood) }
            if let meaning { signal.meaning.append(meaning) }
            signal.gratitudeNotes += gratitude
            result[day] = signal
        }
        return result
    }

    /// A one-line preview of an entry: the first part with text, white space folded into single spaces, at most
    /// `limit` characters. Longer text is cut at a word boundary and ends with "…".
    public static func preview(of entry: MindJournalEntry, limit: Int = 120) -> String {
        guard limit > 0, let part = entry.parts.first(where: { hasWords($0.text) }) else { return "" }
        let text = part.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard text.count > limit else { return text }
        let room = text.prefix(limit - 1)
        var cut = room
        // The cut ends a word when the next character is a space; otherwise go back to the last space.
        if text[room.endIndex] != " ", let space = room.lastIndex(of: " ") {
            cut = room[..<space]
        }
        while let last = cut.last, last == " " || ",;:.-–—".contains(last) {
            cut = cut.dropLast()
        }
        if cut.isEmpty { cut = room }
        return String(cut) + "…"
    }

    /// The title shown above a part: its question, or "Free writing" for free text and unknown ids.
    public static func heading(of part: MindJournalPart) -> String {
        part.promptID.flatMap(MindPrompts.question(for:)) ?? tr("Free writing", "Frei geschrieben")
    }

    // MARK: Files

    private static func hasWords(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func list<T: Decodable>(_ type: T.Type, from data: Data) -> [T] {
        let elements = try? decoder().decode([MindLossyElement<T>].self, from: data)
        return elements?.compactMap(\.value) ?? []
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                if let date = parseDate(text) { return date }
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO-8601 date: \(text)")
            }
            // Foundation's default: seconds since 2001-01-01.
            return Date(timeIntervalSinceReferenceDate: try container.decode(Double.self))
        }
        return decoder
    }

    private static func parseDate(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let plain = Date.ISO8601FormatStyle()
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        for style in trimmed.contains(".") ? [fractional, plain] : [plain, fractional] {
            if let date = try? Date(trimmed, strategy: style) { return date }
        }
        return nil
    }
}
