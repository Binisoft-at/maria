import Foundation

// The Mind module: data types shared by the score engine, the writing journal, the profile and the coach.
// Everything here is plain Foundation and Codable. Nothing is a SwiftData model: Mind data lives in
// device-only files (journal, profile, weekly checks, chat) and is never part of the CloudKit schema.

// MARK: - Days

/// Calendar days as "yyyy-MM-dd" strings, the same form the Binisoft exchange uses.
public enum MindDays {
    /// The day of `date` in `timeZone`.
    public static func day(_ date: Date, timeZone: TimeZone = .current) -> String {
        ExchangeDate.day(date, timeZone: timeZone)
    }

    /// `day` moved by `days` (negative = earlier). Nil for a malformed day.
    public static func day(_ day: String, adding days: Int) -> String? {
        BinisoftExchange.day(day, adding: days)
    }

    /// The `count` days ending on `day`, oldest first. Empty for a malformed day.
    public static func window(endingOn day: String, count: Int) -> [String] {
        guard count > 0 else { return [] }
        return (0..<count).reversed().compactMap { Self.day(day, adding: -$0) }
    }
}

// MARK: - Score inputs

/// Mind is the head (mood, calm, energy, practice, goals); Soul is the heart (meaning, connection,
/// gratitude, values, stillness).
public enum MindSide: String, Codable, CaseIterable, Sendable, Identifiable {
    case mind, soul

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mind: return "Mind"
        case .soul: return "Soul"
        }
    }

    public var subtitle: String {
        switch self {
        case .mind: return tr("Mood, calm, energy, practice and goals", "Stimmung, Ruhe, Energie, Übung und Ziele")
        case .soul: return tr("Meaning, connection, gratitude, values and stillness", "Sinn, Verbundenheit, Dankbarkeit, Werte und Stille")
        }
    }

    public var symbol: String {
        switch self {
        case .mind: return "brain.head.profile"
        case .soul: return "heart.circle"
        }
    }
}

/// One check-in as the score sees it.
public struct MindCheckInSignal: Codable, Equatable, Sendable {
    /// 1 = drained … 5 = wired.
    public var energy: Int
    /// 1 = awful … 5 = great.
    public var pleasantness: Int
    /// `MindState` raw values.
    public var mindStates: [String]

    public init(energy: Int, pleasantness: Int, mindStates: [String] = []) {
        self.energy = energy
        self.pleasantness = pleasantness
        self.mindStates = mindStates
    }

    public init(_ answers: CheckInAnswers) {
        self.init(energy: answers.energy, pleasantness: answers.pleasantness,
                  mindStates: answers.mind.map(\.rawValue).sorted())
    }
}

/// Everything the score needs about one day. The app fills it from check-ins, sessions, routines and the
/// journal; the engine never reads app storage itself.
public struct MindDayInput: Codable, Equatable, Sendable {
    /// "yyyy-MM-dd" in the device time zone.
    public var day: String
    public var checkIns: [MindCheckInSignal]
    /// Mood after a session, 1…5 (0 = not given is left out).
    public var sessionMoodsAfter: [Int]
    /// moodAfter − moodBefore for sessions with both moods.
    public var moodLifts: [Int]
    /// Completed mindful minutes (sleep and routine sessions left out), like the exchange's `mindful_min`.
    public var mindfulMinutes: Double
    /// The part of `mindfulMinutes` spent in practice kinds that match the person's chosen goals.
    public var goalMinutes: Double
    /// The morning routine exists and was planned for this weekday.
    public var routinePlanned: Bool
    /// The morning routine was done (at least one step) on this day.
    public var routineDone: Bool
    /// Journal entries written on this day.
    public var journalEntries: Int
    /// "How do you feel?" ratings from journal entries, 1…5.
    public var journalMoods: [Int]
    /// "How meaningful did the day feel?" ratings from journal entries, 1…5.
    public var journalMeaning: [Int]
    /// Journal parts that answer a gratitude prompt, plus gratitude practices done.
    public var gratitudeNotes: Int
    /// Heart and meaning practices done: kindness, compassion, gratitude, values visualisations, prayers and
    /// incantations the person runs.
    public var heartPractices: Int

    public init(day: String, checkIns: [MindCheckInSignal] = [], sessionMoodsAfter: [Int] = [], moodLifts: [Int] = [],
                mindfulMinutes: Double = 0, goalMinutes: Double = 0, routinePlanned: Bool = false, routineDone: Bool = false,
                journalEntries: Int = 0, journalMoods: [Int] = [], journalMeaning: [Int] = [], gratitudeNotes: Int = 0,
                heartPractices: Int = 0) {
        self.day = day
        self.checkIns = checkIns
        self.sessionMoodsAfter = sessionMoodsAfter
        self.moodLifts = moodLifts
        self.mindfulMinutes = mindfulMinutes
        self.goalMinutes = goalMinutes
        self.routinePlanned = routinePlanned
        self.routineDone = routineDone
        self.journalEntries = journalEntries
        self.journalMoods = journalMoods
        self.journalMeaning = journalMeaning
        self.gratitudeNotes = gratitudeNotes
        self.heartPractices = heartPractices
    }
}

/// The weekly self-check: eight statements, each answered 1 (not at all) … 5 (completely).
public enum MindWeeklyItem: String, Codable, CaseIterable, Sendable, Identifiable {
    case calm, energy, focus, goals
    case meaning, connection, gratitude, values

    public var id: String { rawValue }

    public var side: MindSide {
        switch self {
        case .calm, .energy, .focus, .goals: return .mind
        case .meaning, .connection, .gratitude, .values: return .soul
        }
    }

    /// The statement the person rates, about the last seven days.
    public var statement: String {
        switch self {
        case .calm: return tr("I mostly felt calm and at ease.", "Ich war meistens ruhig und gelassen.")
        case .energy: return tr("I had energy for what matters to me.", "Ich hatte Energie für das, was mir wichtig ist.")
        case .focus: return tr("I could focus well.", "Ich konnte mich gut konzentrieren.")
        case .goals: return tr("I moved closer to my goals.", "Ich bin meinen Zielen nähergekommen.")
        case .meaning: return tr("What I did felt meaningful.", "Was ich getan habe, fühlte sich sinnvoll an.")
        case .connection: return tr("I felt connected to other people.", "Ich fühlte mich mit anderen Menschen verbunden.")
        case .gratitude: return tr("I felt grateful for something.", "Ich war für etwas dankbar.")
        case .values: return tr("I lived by my values.", "Ich habe nach meinen Werten gelebt.")
        }
    }

    /// Labels for the five steps of the answer scale.
    public static var scaleLabels: [String] {
        [tr("Not at all", "Gar nicht"), tr("A little", "Ein wenig"), tr("Half and half", "Teils, teils"),
         tr("Mostly", "Größtenteils"), tr("Completely", "Voll und ganz")]
    }
}

public struct MindWeeklyCheck: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    /// The day it was answered, "yyyy-MM-dd".
    public var day: String
    /// `MindWeeklyItem` raw value → 1…5. Items the person skipped are missing.
    public var answers: [String: Int]

    public init(id: UUID = UUID(), date: Date, day: String, answers: [String: Int]) {
        self.id = id
        self.date = date
        self.day = day
        self.answers = answers
    }

    /// The answer to `item`, only when it is within 1…5.
    public func value(_ item: MindWeeklyItem) -> Int? {
        guard let value = answers[item.rawValue], (1...5).contains(value) else { return nil }
        return value
    }
}

public struct MindScoreSettings: Codable, Equatable, Sendable {
    /// The person's daily practice goal in minutes (Settings, default 15).
    public var dailyGoalMinutes: Double
    /// The person chose at least one goal (UserGoal) in Maria.
    public var hasGoals: Bool

    public init(dailyGoalMinutes: Double = 15, hasGoals: Bool = false) {
        self.dailyGoalMinutes = dailyGoalMinutes
        self.hasGoals = hasGoals
    }
}

// MARK: - Score results

/// One part of a score, with what went into it.
public struct MindComponent: Codable, Equatable, Sendable, Identifiable {
    /// Stable id, e.g. "mood", "calm", "practice" or "meaning".
    public var id: String
    /// Localised short title.
    public var title: String
    /// Localised plain sentence about the inputs ("4 check-ins, mood on average 3.8 of 5").
    public var detail: String
    /// Share of the side's score, 0…1. The weights of one side add up to 1.
    public var weight: Double
    /// 0…100, nil when the window has no data for it.
    public var value: Int?

    public init(id: String, title: String, detail: String, weight: Double, value: Int?) {
        self.id = id
        self.title = title
        self.detail = detail
        self.weight = weight
        self.value = value
    }
}

public struct MindScore: Codable, Equatable, Sendable {
    public var side: MindSide
    /// 0…100. Nil when there is not enough data – never 0 for "unknown".
    public var value: Int?
    /// Share of the weight that had data, 0…1.
    public var coverage: Double
    public var components: [MindComponent]
    /// Localised hint about what would make the score work, when `value` is nil.
    public var missingHint: String?

    public init(side: MindSide, value: Int?, coverage: Double, components: [MindComponent], missingHint: String? = nil) {
        self.side = side
        self.value = value
        self.coverage = coverage
        self.components = components
        self.missingHint = missingHint
    }
}

/// Mind and Soul for one day, worked out from the seven days that end on it.
public struct MindScoreReport: Codable, Equatable, Sendable {
    /// Raised when the way the score is worked out changes.
    public static let version = 1

    public var day: String
    public var mind: MindScore
    public var soul: MindScore

    public init(day: String, mind: MindScore, soul: MindScore) {
        self.day = day
        self.mind = mind
        self.soul = soul
    }

    public subscript(side: MindSide) -> MindScore {
        switch side {
        case .mind: return mind
        case .soul: return soul
        }
    }
}

// MARK: - Writing journal

/// Who may read a part of a journal entry. Undecided counts as private.
public enum MindSharing: String, Codable, CaseIterable, Sendable {
    case undecided
    case keepPrivate = "private"
    case shared
}

public struct MindJournalPart: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// The prompt this part answers; nil = free writing.
    public var promptID: String?
    public var text: String
    public var sharing: MindSharing

    public init(id: UUID = UUID(), promptID: String? = nil, text: String, sharing: MindSharing = .undecided) {
        self.id = id
        self.promptID = promptID
        self.text = text
        self.sharing = sharing
    }

    /// Only an explicit "Maria may read this" shares a part.
    public var isShared: Bool { sharing == .shared }
}

public struct MindJournalEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var createdAt: Date
    public var updatedAt: Date
    public var parts: [MindJournalPart]
    /// "How do you feel?" 1…5, optional.
    public var mood: Int?
    /// "How meaningful did the day feel?" 1…5, optional.
    public var meaning: Int?

    public init(id: UUID = UUID(), createdAt: Date, updatedAt: Date? = nil, parts: [MindJournalPart],
                mood: Int? = nil, meaning: Int? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.parts = parts
        self.mood = mood
        self.meaning = meaning
    }

    public func day(timeZone: TimeZone = .current) -> String { MindDays.day(createdAt, timeZone: timeZone) }

    /// No part has any text.
    public var isEmpty: Bool {
        parts.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Some part with text still waits for "private or may Maria read it?".
    public var needsSharingDecision: Bool {
        parts.contains { $0.sharing == .undecided && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public var sharedParts: [MindJournalPart] { parts.filter(\.isShared) }

    /// Parts with text that Maria may not read (private or undecided).
    public var privatePartCount: Int {
        parts.filter { !$0.isShared && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }
}

/// Groups of journal prompts.
public enum MindPromptTheme: String, Codable, CaseIterable, Sendable, Identifiable {
    case hard, performance, gratitude, meaning, morning, evening

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hard: return tr("Hard days", "Schwere Tage")
        case .performance: return tr("Growth and goals", "Wachstum und Ziele")
        case .gratitude: return tr("Gratitude", "Dankbarkeit")
        case .meaning: return tr("Meaning and values", "Sinn und Werte")
        case .morning: return tr("Morning", "Morgen")
        case .evening: return tr("Evening review", "Abendrückblick")
        }
    }

    public var symbol: String {
        switch self {
        case .hard: return "cloud.rain"
        case .performance: return "flag.checkered"
        case .gratitude: return "hands.sparkles"
        case .meaning: return "heart.text.square"
        case .morning: return "sunrise"
        case .evening: return "moon.stars"
        }
    }
}

/// A journal question. The question text comes from `MindPrompts` so it follows the app language.
public struct MindPrompt: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var theme: MindPromptTheme
    /// Answering it counts as a gratitude note for the Soul score.
    public var countsAsGratitude: Bool

    public init(id: String, theme: MindPromptTheme, countsAsGratitude: Bool = false) {
        self.id = id
        self.theme = theme
        self.countsAsGratitude = countsAsGratitude
    }
}

// MARK: - Profile ("base"), goals and memory

/// How the coach talks. Honest is the default.
public enum MindCoachStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case gentle, honest, demanding

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gentle: return tr("Gentle", "Sanft")
        case .honest: return tr("Honest", "Ehrlich")
        case .demanding: return tr("Demanding", "Fordernd")
        }
    }

    public var detail: String {
        switch self {
        case .gentle: return tr("Warm and patient, few challenges.", "Warm und geduldig, wenig Druck.")
        case .honest: return tr("Warm and direct: says what she sees and asks for the next step.",
                                "Warm und direkt: sagt, was sie sieht, und fragt nach dem nächsten Schritt.")
        case .demanding: return tr("High standards, names excuses, holds you to your word – never shaming.",
                                   "Hohe Ansprüche, benennt Ausreden, nimmt dich beim Wort – ohne Beschämen.")
        }
    }
}

public struct MindGoal: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var why: String
    public var createdAt: Date
    public var doneAt: Date?

    public init(id: UUID = UUID(), title: String, why: String = "", createdAt: Date, doneAt: Date? = nil) {
        self.id = id
        self.title = title
        self.why = why
        self.createdAt = createdAt
        self.doneAt = doneAt
    }

    public var isDone: Bool { doneAt != nil }
}

/// Something the person confirmed Maria should remember for later chats.
public struct MindMemoryNote: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var createdAt: Date

    public init(id: UUID = UUID(), text: String, createdAt: Date) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

/// The person's base: what another AI or the person wrote about their mental health, their goals,
/// the notes Maria may remember, and how the coach should talk. Device-only file.
public struct MindProfile: Codable, Equatable, Sendable {
    /// Free text pasted from another AI or written by the person.
    public var baseText: String
    public var baseUpdatedAt: Date?
    /// Maria may read the base text in the chat.
    public var shareBase: Bool
    public var goals: [MindGoal]
    public var memory: [MindMemoryNote]
    public var style: MindCoachStyle

    public init(baseText: String = "", baseUpdatedAt: Date? = nil, shareBase: Bool = false, goals: [MindGoal] = [],
                memory: [MindMemoryNote] = [], style: MindCoachStyle = .honest) {
        self.baseText = baseText
        self.baseUpdatedAt = baseUpdatedAt
        self.shareBase = shareBase
        self.goals = goals
        self.memory = memory
        self.style = style
    }

    public static let empty = MindProfile()

    public var openGoals: [MindGoal] { goals.filter { !$0.isDone } }
}

// MARK: - Coach snapshot

/// One session as the coach may see it. Notes never go in here.
public struct MindSessionSummary: Codable, Equatable, Sendable {
    public var startedAt: Date
    public var day: String
    public var kindRaw: String
    public var title: String
    public var practiceID: String
    public var minutes: Double
    /// 1…5, 0 = not given.
    public var moodBefore: Int
    public var moodAfter: Int
    public var completed: Bool

    public init(startedAt: Date, day: String, kindRaw: String, title: String, practiceID: String, minutes: Double,
                moodBefore: Int = 0, moodAfter: Int = 0, completed: Bool = true) {
        self.startedAt = startedAt
        self.day = day
        self.kindRaw = kindRaw
        self.title = title
        self.practiceID = practiceID
        self.minutes = minutes
        self.moodBefore = moodBefore
        self.moodAfter = moodAfter
        self.completed = completed
    }
}

/// Rituals on one day. Prayer and incantation titles stay out: only counts.
public struct MindRoutineDay: Codable, Equatable, Sendable {
    public var day: String
    public var morningPlanned: Bool
    public var morningDone: Bool
    public var prayersDone: Int
    public var incantationsDone: Int

    public init(day: String, morningPlanned: Bool = false, morningDone: Bool = false, prayersDone: Int = 0,
                incantationsDone: Int = 0) {
        self.day = day
        self.morningPlanned = morningPlanned
        self.morningDone = morningDone
        self.prayersDone = prayersDone
        self.incantationsDone = incantationsDone
    }
}

/// A practice the coach may propose. The app only lists practices Maria may propose unasked.
public struct MindPracticeInfo: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var kindRaw: String
    public var minutes: Int
    public var tags: [String]

    public init(id: String, title: String, kindRaw: String, minutes: Int, tags: [String] = []) {
        self.id = id
        self.title = title
        self.kindRaw = kindRaw
        self.minutes = minutes
        self.tags = tags
    }
}

/// Everything the coach's tools may read, gathered by the app before a message is sent. Plain values,
/// so the tools run off the main actor.
public struct MindCoachSnapshot: Codable, Equatable, Sendable {
    /// "yyyy-MM-dd" today.
    public var today: String
    /// Score reports for the last 28 days, oldest first. The last one is today's.
    public var reports: [MindScoreReport]
    /// Check-ins on this device, newest first.
    public var checkIns: [CheckInRecord]
    /// Sessions of the last 28 days, newest first.
    public var sessions: [MindSessionSummary]
    /// Rituals of the last 28 days, oldest first.
    public var routines: [MindRoutineDay]
    /// All journal entries, newest first. Tools only ever read the shared parts.
    public var journal: [MindJournalEntry]
    /// Weekly checks, newest first.
    public var weekly: [MindWeeklyCheck]
    public var profile: MindProfile
    /// `UserGoal` raw values the person chose in Maria (breaks, stress, sleep, …).
    public var chosenGoals: [String]
    /// Practices Maria may propose, already filtered by the app.
    public var practices: [MindPracticeInfo]
    /// The person chose prayer or spiritual content, so the coach may bring it up.
    public var spiritualChosen: Bool
    /// Current streak of days with a session.
    public var streak: Int

    public init(today: String, reports: [MindScoreReport] = [], checkIns: [CheckInRecord] = [],
                sessions: [MindSessionSummary] = [], routines: [MindRoutineDay] = [], journal: [MindJournalEntry] = [],
                weekly: [MindWeeklyCheck] = [], profile: MindProfile = .empty, chosenGoals: [String] = [],
                practices: [MindPracticeInfo] = [], spiritualChosen: Bool = false, streak: Int = 0) {
        self.today = today
        self.reports = reports
        self.checkIns = checkIns
        self.sessions = sessions
        self.routines = routines
        self.journal = journal
        self.weekly = weekly
        self.profile = profile
        self.chosenGoals = chosenGoals
        self.practices = practices
        self.spiritualChosen = spiritualChosen
        self.streak = streak
    }
}

// MARK: - Coach tools

/// A tool the coach can call. The app wraps it for the AI kit; the schema is a JSON Schema object as text.
public struct MindToolSpec: Equatable, Sendable {
    public let name: String
    public let description: String
    public let schemaJSON: String
    /// Proposal tools only show the person a card; they run one after another.
    public let isProposal: Bool

    public init(name: String, description: String, schemaJSON: String, isProposal: Bool) {
        self.name = name
        self.description = description
        self.schemaJSON = schemaJSON
        self.isProposal = isProposal
    }
}

/// Something the coach suggests. Nothing happens until the person taps "Add" or "Start".
public enum MindProposal: Codable, Equatable, Sendable, Identifiable {
    case practice(id: String, title: String, minutes: Int, why: String)
    case journalPrompt(question: String, why: String)
    case goal(title: String, why: String)
    case memory(text: String)

    public var id: String {
        switch self {
        case .practice(let id, _, _, _): return "practice:" + id
        case .journalPrompt(let question, _): return "prompt:" + question
        case .goal(let title, _): return "goal:" + title
        case .memory(let text): return "memory:" + text
        }
    }
}

/// What a tool call gives back.
public enum MindToolOutcome: Equatable, Sendable {
    /// Text (usually compact JSON) for the model.
    case text(String)
    /// A proposal for the app to show, and the text the model gets back.
    case proposal(MindProposal, reply: String)
    /// A problem with the call, sent to the model as an error result.
    case failure(String)
}

// MARK: - Lenient decoding

// The Mind files stay on the device for years, and later versions add fields. A field that is missing or can't be
// read gets the same default as the memberwise init, so an older or partly broken record still loads. A record
// without anything worth keeping (no date, no text) throws, and the lists that hold it skip just that one.

/// Decodes one element of a list without failing the list: a broken element becomes nil.
struct MindLossyElement<Element: Decodable>: Decodable {
    let value: Element?

    init(from decoder: Decoder) throws {
        value = try? decoder.singleValueContainer().decode(Element.self)
    }
}

/// A coding key for dictionaries with free keys.
struct MindAnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

extension KeyedDecodingContainer {
    /// The value for `key`, or nil when it is missing, null or of the wrong type.
    fileprivate func mindValue<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        try? decodeIfPresent(type, forKey: key)
    }

    /// The readable elements of the list at `key`; broken elements are skipped, a missing list is empty.
    fileprivate func mindList<T: Decodable>(_ type: T.Type, _ key: Key) -> [T] {
        let elements: [MindLossyElement<T>]? = try? decodeIfPresent([MindLossyElement<T>].self, forKey: key)
        return elements?.compactMap(\.value) ?? []
    }

    fileprivate func mindCorrupted(_ key: Key, _ reason: String) -> DecodingError {
        DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: reason)
    }
}

/// Noon of a "yyyy-MM-dd" day in the device time zone, for records that only kept the day.
private func mindNoon(of day: String) -> Date? {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, MindDays.day(day, adding: 0) == day else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
}

extension MindJournalPart {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let text = c.mindValue(String.self, .text) else { throw c.mindCorrupted(.text, "A journal part needs its text.") }
        self.init(id: c.mindValue(UUID.self, .id) ?? UUID(),
                  promptID: c.mindValue(String.self, .promptID),
                  text: text,
                  // An unknown choice counts as undecided, which is private.
                  sharing: c.mindValue(MindSharing.self, .sharing) ?? .undecided)
    }
}

extension MindJournalEntry {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let created = c.mindValue(Date.self, .createdAt)
        let updated = c.mindValue(Date.self, .updatedAt)
        let parts = c.mindList(MindJournalPart.self, .parts)
        guard created != nil || updated != nil || !parts.isEmpty else {
            throw c.mindCorrupted(.createdAt, "A journal entry needs a date or a part.")
        }
        self.init(id: c.mindValue(UUID.self, .id) ?? UUID(),
                  createdAt: created ?? updated ?? Date(timeIntervalSince1970: 0),
                  updatedAt: updated,
                  parts: parts,
                  mood: c.mindValue(Int.self, .mood),
                  meaning: c.mindValue(Int.self, .meaning))
    }
}

extension MindWeeklyCheck {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let storedDate = c.mindValue(Date.self, .date)
        let storedDay = c.mindValue(String.self, .day)
        guard let date = storedDate ?? storedDay.flatMap(mindNoon(of:)) else {
            throw c.mindCorrupted(.date, "A weekly check needs its date or day.")
        }
        var answers: [String: Int] = [:]
        if let nested = try? c.nestedContainer(keyedBy: MindAnyKey.self, forKey: .answers) {
            for key in nested.allKeys {
                if let value = try? nested.decode(Int.self, forKey: key) { answers[key.stringValue] = value }
            }
        }
        self.init(id: c.mindValue(UUID.self, .id) ?? UUID(),
                  date: date,
                  day: storedDay ?? MindDays.day(date),
                  answers: answers)
    }
}

extension MindGoal {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let title = c.mindValue(String.self, .title)
        let why = c.mindValue(String.self, .why)
        guard title != nil || why != nil else { throw c.mindCorrupted(.title, "A goal needs a title.") }
        self.init(id: c.mindValue(UUID.self, .id) ?? UUID(),
                  title: title ?? "",
                  why: why ?? "",
                  createdAt: c.mindValue(Date.self, .createdAt) ?? Date(timeIntervalSince1970: 0),
                  doneAt: c.mindValue(Date.self, .doneAt))
    }
}

extension MindMemoryNote {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let text = c.mindValue(String.self, .text) else { throw c.mindCorrupted(.text, "A memory note needs its text.") }
        self.init(id: c.mindValue(UUID.self, .id) ?? UUID(),
                  text: text,
                  createdAt: c.mindValue(Date.self, .createdAt) ?? Date(timeIntervalSince1970: 0))
    }
}

extension MindProfile {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(baseText: c.mindValue(String.self, .baseText) ?? "",
                  baseUpdatedAt: c.mindValue(Date.self, .baseUpdatedAt),
                  shareBase: c.mindValue(Bool.self, .shareBase) ?? false,
                  goals: c.mindList(MindGoal.self, .goals),
                  memory: c.mindList(MindMemoryNote.self, .memory),
                  style: c.mindValue(MindCoachStyle.self, .style) ?? .honest)
    }
}
