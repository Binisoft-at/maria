import Foundation

/// When bells ring inside a segment.
public struct BellPlan: Codable, Hashable, Sendable {
    public var atStart: Bool
    public var atEnd: Bool
    /// Repeating bell every N seconds inside the segment (Insight-Timer style interval bells).
    public var interval: TimeInterval?

    public init(atStart: Bool = false, atEnd: Bool = false, interval: TimeInterval? = nil) {
        self.atStart = atStart
        self.atEnd = atEnd
        self.interval = interval
    }

    public static let off = BellPlan()

    public var isEmpty: Bool { !atStart && !atEnd && (interval ?? 0) <= 0 }

    /// Parses "start", "end", "both", "start;end", "every 5m", "start;every:60", "none".
    public init(string raw: String) {
        self.init()
        let parts = raw.lowercased()
            .replacingOccurrences(of: "|", with: ";")
            .replacingOccurrences(of: "+", with: ";")
            .replacingOccurrences(of: ",", with: ";")
            .split(separator: ";")
            .map { String($0).trimmed }
        for part in parts where !part.isEmpty {
            if part == "start" || part == "begin" || part == "beginning" { atStart = true }
            else if part == "end" || part == "finish" { atEnd = true }
            else if part == "both" || part == "yes" || part == "true" { atStart = true; atEnd = true }
            else if part.hasPrefix("every") || part.hasPrefix("interval") {
                let value = part
                    .replacingOccurrences(of: "every", with: "")
                    .replacingOccurrences(of: "interval", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: " :=")).trimmed
                if let seconds = TimeCode.parse(value), seconds >= 5 { interval = seconds }
            }
        }
    }

    public var notation: String {
        var parts: [String] = []
        if atStart && atEnd { parts.append("both") }
        else if atStart { parts.append("start") }
        else if atEnd { parts.append("end") }
        if let interval, interval > 0 { parts.append("every \(TimeCode.clock(interval))") }
        return parts.joined(separator: ";")
    }
}

/// One phase on a practice's timeline (e.g. "Release · 0:00–0:30").
public struct Segment: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: SegmentKind
    public var title: String
    public var duration: TimeInterval
    /// Spoken at the start of the segment. Supports `[pause 2s]` markup.
    public var text: String
    /// Shown on screen (not spoken).
    public var caption: String
    public var breath: BreathPattern?
    public var bell: BellPlan
    /// Optional voice-style override for this segment.
    public var style: VoiceStyle?

    public init(id: UUID = UUID(), kind: SegmentKind, title: String, duration: TimeInterval, text: String = "", caption: String = "", breath: BreathPattern? = nil, bell: BellPlan = .off, style: VoiceStyle? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.duration = max(0, duration)
        self.text = text
        self.caption = caption
        self.breath = breath
        self.bell = bell
        self.style = style
    }

    enum CodingKeys: String, CodingKey { case id, kind, title, duration, text, caption, breath, bell, style }

    /// Lenient: segments travel as JSON inside `Practice.segmentsData` through iCloud, between app versions.
    /// A kind or style from a newer version, or a missing field, must not cost the practice its whole timeline.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.routineValue(.id, default: UUID())
        kind = c.routineValue(.kind, default: .speak)
        title = c.routineValue(.title, default: "")
        duration = max(0, c.routineValue(.duration, default: TimeInterval(0)))
        text = c.routineValue(.text, default: "")
        caption = c.routineValue(.caption, default: "")
        breath = try? c.decodeIfPresent(BreathPattern.self, forKey: .breath)
        bell = c.routineValue(.bell, default: .off)
        style = try? c.decodeIfPresent(VoiceStyle.self, forKey: .style)
    }
}

/// An extra spoken line at an absolute time of the practice (e.g. a gentle reminder mid-way).
public struct Cue: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var at: TimeInterval
    public var text: String

    public init(id: UUID = UUID(), at: TimeInterval, text: String) {
        self.id = id
        self.at = max(0, at)
        self.text = text
    }
}

/// A card of background knowledge shown with a practice ("No 'me'", "Label, don't follow" …).
public struct PracticeNote: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var text: String

    public init(id: UUID = UUID(), title: String, text: String) {
        self.id = id
        self.title = title
        self.text = text
    }
}

/// Platform-independent description of a practice. The app stores this inside SwiftData.
public struct PracticeSpec: Codable, Hashable, Sendable, Identifiable {
    /// Stable external id (slug) – used to update instead of duplicate on re-import.
    public var id: String
    public var title: String
    public var subtitle: String
    public var summary: String
    public var kind: PracticeKind
    public var tags: [String]
    public var collections: [String]
    public var segments: [Segment]
    public var cues: [Cue]
    public var notes: [PracticeNote]
    public var style: VoiceStyle
    /// "male", "female", "apple" or an ElevenLabs voice id. Empty = default voice.
    public var voice: String
    public var soundscape: Soundscape
    public var palette: Palette
    public var symbol: String
    /// 0 none · 1 low · 2 medium · 3 high
    public var priority: Int
    public var favorite: Bool

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        summary: String = "",
        kind: PracticeKind = .meditation,
        tags: [String] = [],
        collections: [String] = [],
        segments: [Segment] = [],
        cues: [Cue] = [],
        notes: [PracticeNote] = [],
        style: VoiceStyle? = nil,
        voice: String = "",
        soundscape: Soundscape = .silence,
        palette: Palette? = nil,
        symbol: String? = nil,
        priority: Int = 0,
        favorite: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.summary = summary
        self.kind = kind
        self.tags = tags
        self.collections = collections
        self.segments = segments
        self.cues = cues
        self.notes = notes
        self.style = style ?? kind.defaultStyle
        self.voice = voice
        self.soundscape = soundscape
        self.palette = palette ?? kind.defaultPalette
        self.symbol = symbol ?? kind.symbol
        self.priority = priority
        self.favorite = favorite
    }

    public var duration: TimeInterval { segments.reduce(0) { $0 + $1.duration } }

    /// Start time of every segment.
    public var segmentStarts: [TimeInterval] {
        var starts: [TimeInterval] = []
        var t: TimeInterval = 0
        for segment in segments {
            starts.append(t)
            t += segment.duration
        }
        return starts
    }

    /// Scales every segment (and cue) proportionally so the practice lasts `target` seconds.
    public func scaled(to target: TimeInterval) -> PracticeSpec {
        let current = duration
        guard current > 0, target > 0 else { return self }
        let factor = target / current
        var copy = self
        copy.segments = segments.map { segment in
            var s = segment
            s.duration = (segment.duration * factor).rounded()
            return s
        }
        // Fix rounding drift on the last segment.
        let drift = target - copy.duration
        if !copy.segments.isEmpty {
            copy.segments[copy.segments.count - 1].duration = max(1, copy.segments[copy.segments.count - 1].duration + drift)
        }
        copy.cues = cues.map { cue in
            var c = cue
            c.at = (cue.at * factor).rounded()
            return c
        }
        return copy
    }

    /// Re-generates ids so a copy can be stored next to the original.
    public func duplicated(title newTitle: String? = nil) -> PracticeSpec {
        var copy = self
        let baseTitle = newTitle ?? tr("\(title) Copy", "\(title) (Kopie)")
        copy.title = baseTitle
        copy.id = "\(baseTitle.slug)-\(UUID().uuidString.prefix(6).lowercased())"
        copy.segments = segments.map { var s = $0; s.id = UUID(); return s }
        copy.cues = cues.map { var c = $0; c.id = UUID(); return c }
        copy.notes = notes.map { var n = $0; n.id = UUID(); return n }
        return copy
    }

    /// Every piece of text that will be spoken, in timeline order.
    public var spokenTexts: [String] {
        Timeline(spec: self).speechItems.map(\.text)
    }
}

/// A recurring situation ("Before a hard conversation") linked to the practices that help.
public struct SituationSpec: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var detail: String
    public var symbol: String
    public var palette: Palette
    public var style: VoiceStyle?
    public var practiceIDs: [String]

    public init(id: String, title: String, detail: String = "", symbol: String = "lifepreserver", palette: Palette = .ember, style: VoiceStyle? = nil, practiceIDs: [String] = []) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.palette = palette
        self.style = style
        self.practiceIDs = practiceIDs
    }
}

/// A journal entry (e.g. history from Insight Timer or Calm converted by an AI).
public struct LogSpec: Codable, Hashable, Sendable {
    public var date: Date
    public var duration: TimeInterval
    public var title: String
    public var kind: PracticeKind
    public var practiceID: String
    public var moodBefore: Int
    public var moodAfter: Int
    public var note: String
    public var source: LogSource

    public init(date: Date, duration: TimeInterval, title: String, kind: PracticeKind = .meditation, practiceID: String = "", moodBefore: Int = 0, moodAfter: Int = 0, note: String = "", source: LogSource = .imported) {
        self.date = date
        self.duration = duration
        self.title = title
        self.kind = kind
        self.practiceID = practiceID
        self.moodBefore = moodBefore
        self.moodAfter = moodAfter
        self.note = note
        self.source = source
    }
}

/// A recurring reminder that suggests a practice at a time of day.
public struct ReminderSpec: Codable, Hashable, Sendable {
    public var practiceID: String
    public var title: String
    /// Calendar weekdays, 1 = Sunday … 7 = Saturday. Empty = every day.
    public var weekdays: [Int]
    public var hour: Int
    public var minute: Int

    public init(practiceID: String, title: String, weekdays: [Int] = [], hour: Int, minute: Int) {
        self.practiceID = practiceID
        self.title = title
        self.weekdays = weekdays.sorted()
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
    }

    public static func parseWeekdays(_ raw: String) -> [Int] {
        let key = raw.normalizedKey
        if key.isEmpty || ["daily", "every_day", "everyday", "all", "täglich", "jeden_tag"].contains(key) { return [] }
        if ["weekdays", "workdays", "werktags", "wochentags"].contains(key) { return [2, 3, 4, 5, 6] }
        if ["weekend", "weekends", "wochenende"].contains(key) { return [1, 7] }
        let names: [String: Int] = [
            "sun": 1, "sunday": 1, "so": 1, "sonntag": 1,
            "mon": 2, "monday": 2, "mo": 2, "montag": 2,
            "tue": 3, "tues": 3, "tuesday": 3, "di": 3, "dienstag": 3,
            "wed": 4, "wednesday": 4, "mi": 4, "mittwoch": 4,
            "thu": 5, "thur": 5, "thurs": 5, "thursday": 5, "do": 5, "donnerstag": 5,
            "fri": 6, "friday": 6, "fr": 6, "freitag": 6,
            "sat": 7, "saturday": 7, "sa": 7, "samstag": 7, "sonnabend": 7,
        ]
        var result = Set<Int>()
        for token in raw.lowercased().split(whereSeparator: { ";, |/".contains($0) }) {
            let t = String(token).trimmed
            if let n = names[t] { result.insert(n) }
            else if let n = Int(t), (1...7).contains(n) { result.insert(n) }
        }
        return result.sorted()
    }

    public var weekdayNotation: String {
        if weekdays.isEmpty { return "daily" }
        if weekdays == [2, 3, 4, 5, 6] { return "weekdays" }
        if weekdays == [1, 7] { return "weekend" }
        let names = [1: "sun", 2: "mon", 3: "tue", 4: "wed", 5: "thu", 6: "fri", 7: "sat"]
        return weekdays.compactMap { names[$0] }.joined(separator: ";")
    }
}

/// Everything one import file can contain.
public struct ImportBundle: Codable, Hashable, Sendable {
    public var practices: [PracticeSpec]
    public var situations: [SituationSpec]
    public var logs: [LogSpec]
    public var reminders: [ReminderSpec]

    public init(practices: [PracticeSpec] = [], situations: [SituationSpec] = [], logs: [LogSpec] = [], reminders: [ReminderSpec] = []) {
        self.practices = practices
        self.situations = situations
        self.logs = logs
        self.reminders = reminders
    }

    public var isEmpty: Bool { practices.isEmpty && situations.isEmpty && logs.isEmpty && reminders.isEmpty }
}
