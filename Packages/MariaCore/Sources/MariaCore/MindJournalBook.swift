import Foundation

// CONTRACT STUB – the journal agent replaces the bodies; keep the signatures.

/// The journal's questions, in the app language.
public enum MindPrompts {
    /// Every prompt, in a fixed order.
    public static var all: [MindPrompt] { [] }

    public static func prompt(id: String) -> MindPrompt? { all.first { $0.id == $0.id && $0.id == id } }

    /// The question text of a prompt id; nil for an unknown id.
    public static func question(for id: String) -> String? { nil }

    public static func prompts(in theme: MindPromptTheme) -> [MindPrompt] { all.filter { $0.theme == theme } }

    /// The suggested question for a day and moment. Deterministic: the same on every device and every launch.
    public static func daily(for day: String, moment: DayMoment) -> MindPrompt {
        MindPrompt(id: "free", theme: .evening)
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
public enum MindJournalBook {
    public static func encode(_ entries: [MindJournalEntry]) throws -> Data { try JSONEncoder().encode(entries) }
    public static func decode(_ data: Data) -> [MindJournalEntry] { (try? JSONDecoder().decode([MindJournalEntry].self, from: data)) ?? [] }

    public static func encodeProfile(_ profile: MindProfile) throws -> Data { try JSONEncoder().encode(profile) }
    public static func decodeProfile(_ data: Data) -> MindProfile { (try? JSONDecoder().decode(MindProfile.self, from: data)) ?? .empty }

    public static func encodeWeekly(_ checks: [MindWeeklyCheck]) throws -> Data { try JSONEncoder().encode(checks) }
    public static func decodeWeekly(_ data: Data) -> [MindWeeklyCheck] { (try? JSONDecoder().decode([MindWeeklyCheck].self, from: data)) ?? [] }

    /// Per day "yyyy-MM-dd": what the entries of that day add to the score.
    public static func daySignals(_ entries: [MindJournalEntry], timeZone: TimeZone = .current) -> [String: MindJournalDaySignal] { [:] }

    /// A one-line preview of an entry (first text, at most `limit` characters).
    public static func preview(of entry: MindJournalEntry, limit: Int = 120) -> String { "" }

    /// The title shown above a part: its question, or "Free writing".
    public static func heading(of part: MindJournalPart) -> String { "" }
}
