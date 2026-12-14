import Foundation

public struct ImportIssue: Hashable, Sendable, Identifiable {
    public enum Severity: String, Sendable { case warning, error }
    public var id: String { "\(line)-\(severity.rawValue)-\(message)" }
    public var line: Int
    public var severity: Severity
    public var message: String

    public init(line: Int, severity: Severity, message: String) {
        self.line = line
        self.severity = severity
        self.message = message
    }
}

public struct ImportResult: Sendable {
    public var bundle: ImportBundle
    public var issues: [ImportIssue]

    public var errors: [ImportIssue] { issues.filter { $0.severity == .error } }
    public var warnings: [ImportIssue] { issues.filter { $0.severity == .warning } }
}

/// The Maria import/export format. One CSV file, one header, a `type` column says what each row is.
public enum MariaCSV {
    public struct Column: Hashable, Sendable {
        public var name: String
        public var usedBy: String
        public var help: String
    }

    public static let formatVersion = 1

    /// Canonical column order used for export and documented for AIs.
    public static let columns: [Column] = [
        Column(name: "type", usedBy: "all", help: "practice | segment | cue | note | situation | log | reminder"),
        Column(name: "practice_id", usedBy: "all but log", help: "Stable slug like ultra-rest-short. Segment/cue/note/reminder rows point to their practice with it. Situation rows: one or more practice ids separated by ;"),
        Column(name: "title", usedBy: "practice, segment, note, situation, log, reminder", help: "Display name"),
        Column(name: "subtitle", usedBy: "practice", help: "Short line under the title, e.g. “8 min · after 50 min of work”"),
        Column(name: "kind", usedBy: "practice, segment, log", help: "practice/log: meditation | breathing | mindfulness | body_scan | prayer | break | anchor | sleep | focus | movement | timer | visualization | custom. segment: speak | breathe | rest | activity | prayer | timer"),
        Column(name: "start", usedBy: "segment, cue", help: "Time from the beginning of the practice, m:ss (0:30) or h:mm:ss"),
        Column(name: "end", usedBy: "segment", help: "End time m:ss. Or leave start/end empty and use duration – segments then follow each other"),
        Column(name: "duration", usedBy: "practice, segment, log", help: "m:ss, 90s or 8m. Practice: total length when it has no segments"),
        Column(name: "text", usedBy: "practice, segment, cue, note, situation, log", help: "Segment/cue: words spoken by the voice. [pause 2s] inserts a pause. Practice/situation: description. Log: personal note"),
        Column(name: "caption", usedBy: "segment", help: "Short on-screen hint, not spoken"),
        Column(name: "breath", usedBy: "practice, segment", help: "Breathing pattern in-hold-out-hold in seconds: 4-7-8, 4-4-4-4, 5.5-5.5, 2+1-0-6 (double inhale)"),
        Column(name: "bell", usedBy: "segment", help: "start | end | both | every 5m (combine with ;)"),
        Column(name: "style", usedBy: "practice, segment, situation", help: "meditative | calm | neutral | motivational | prayerful | sleepy"),
        Column(name: "voice", usedBy: "practice", help: "male | female | apple | an ElevenLabs voice id (empty = your default voice)"),
        Column(name: "soundscape", usedBy: "practice", help: "none | rain | ocean | wind | night | drone | bowls | brown_noise | pink_noise"),
        Column(name: "tags", usedBy: "practice", help: "Separated by ; e.g. work;short;calm"),
        Column(name: "collection", usedBy: "practice", help: "Collection names separated by ; (created if missing)"),
        Column(name: "symbol", usedBy: "practice, situation", help: "SF Symbol name, e.g. leaf, moon.stars, wind (optional)"),
        Column(name: "color", usedBy: "practice, situation", help: "dawn | dusk | ocean | forest | sage | ember | night | mist | sand | lavender | stillwater"),
        Column(name: "priority", usedBy: "practice", help: "0 none · 1 low · 2 medium · 3 high"),
        Column(name: "date", usedBy: "log", help: "When it happened: 2026-11-30T07:15 (ISO 8601)"),
        Column(name: "mood_before", usedBy: "log", help: "1 heavy … 5 bright"),
        Column(name: "mood_after", usedBy: "log", help: "1 heavy … 5 bright"),
        Column(name: "source", usedBy: "log", help: "maria | watch | insight_timer | calm | breathing_app | freestyle | imported | other"),
        Column(name: "weekdays", usedBy: "reminder", help: "daily | weekdays | weekend | mon;wed;fri"),
        Column(name: "time", usedBy: "reminder", help: "Time of day, 24h: 07:30"),
    ]

    public static var header: [String] { columns.map(\.name) }

    private static let aliases: [String: String] = [
        "id": "practice_id", "practice": "practice_id", "practiceid": "practice_id", "session_id": "practice_id", "practice_ids": "practice_id",
        "name": "title",
        "category": "kind", "segment_kind": "kind", "step_kind": "kind",
        "from": "start", "at": "start", "begin": "start", "start_time": "start",
        "to": "end", "until": "end", "end_time": "end",
        "length": "duration", "minutes": "duration", "seconds": "duration",
        "script": "text", "instruction": "text", "instructions": "text", "description": "text", "spoken": "text", "spoken_text": "text", "note": "text", "notes": "text", "body": "text",
        "hint": "caption", "on_screen": "caption", "display": "caption",
        "pattern": "breath", "breathing": "breath", "breath_pattern": "breath",
        "bells": "bell",
        "tone": "style", "voice_style": "style", "mode": "style",
        "voice_id": "voice",
        "music": "soundscape", "background": "soundscape", "ambience": "soundscape", "ambient": "soundscape", "sound": "soundscape",
        "tag": "tags",
        "collections": "collection", "group": "collection", "folder": "collection",
        "icon": "symbol", "sf_symbol": "symbol",
        "palette": "color", "colour": "color", "theme": "color",
        "importance": "priority",
        "datetime": "date", "started_at": "date", "timestamp": "date",
        "mood": "mood_after", "moodbefore": "mood_before", "moodafter": "mood_after",
        "app": "source",
        "days": "weekdays", "weekday": "weekdays", "repeat": "weekdays",
        "clock": "time", "time_of_day": "time",
    ]

    private static func canonicalColumn(_ raw: String) -> String {
        let key = raw.normalizedKey
        if header.contains(key) { return key }
        return aliases[key] ?? key
    }

    private enum RowType: String {
        case practice, segment, cue, note, situation, log, reminder

        static func parse(_ raw: String) -> RowType? {
            let key = raw.normalizedKey
            if let t = RowType(rawValue: key) { return t }
            switch key {
            case "session", "meditation", "protocol", "routine", "exercise": return .practice
            case "step", "phase", "part", "block": return .segment
            case "prompt", "line", "reminder_line", "cue_line", "callout": return .cue
            case "card", "info", "tip", "notes": return .note
            case "anchor", "trigger", "scenario": return .situation
            case "history", "entry", "journal", "session_log", "logged": return .log
            case "schedule", "alarm", "notification", "reminders": return .reminder
            default: return nil
            }
        }
    }

    private struct PendingSegment {
        var line: Int
        var start: TimeInterval?
        var duration: TimeInterval?
        var segment: Segment
    }

    private struct PendingPractice {
        var spec: PracticeSpec
        var line: Int
        var targetDuration: TimeInterval?
        var breath: BreathPattern?
        var segments: [PendingSegment] = []
        var implicit = false
    }

    // MARK: Import

    public static func parse(_ text: String, defaultLogSource: LogSource = .imported) -> ImportResult {
        var issues: [ImportIssue] = []
        let records = CSV.parse(text)
        guard !records.isEmpty else {
            return ImportResult(bundle: ImportBundle(), issues: [ImportIssue(line: 0, severity: .error, message: tr("The file is empty.", "Die Datei ist leer."))])
        }

        guard let headerIndex = records.firstIndex(where: { record in
            record.fields.contains(where: { canonicalColumn($0) == "type" })
        }) else {
            return ImportResult(bundle: ImportBundle(), issues: [ImportIssue(line: records[0].line, severity: .error, message: tr("No header row with a “type” column was found. The first line must be the header, e.g. type,practice_id,title,…",
                                                                                                                  "Keine Kopfzeile mit einer Spalte „type“ gefunden. Die erste Zeile muss die Kopfzeile sein, z. B. type,practice_id,title,…"))])
        }

        let headerFields = records[headerIndex].fields.map(canonicalColumn)
        var columnIndex: [String: Int] = [:]
        for (i, name) in headerFields.enumerated() where columnIndex[name] == nil {
            columnIndex[name] = i
        }
        let unknown = headerFields.filter { !header.contains($0) && !$0.isEmpty }
        if !unknown.isEmpty {
            let names = unknown.joined(separator: ", ")
            issues.append(ImportIssue(line: records[headerIndex].line, severity: .warning, message: tr("Ignored unknown columns: \(names)", "Unbekannte Spalten ignoriert: \(names)")))
        }

        var practiceOrder: [String] = []
        var practices: [String: PendingPractice] = [:]
        var cues: [(String, Cue, Int)] = []
        var notes: [(String, PracticeNote)] = []
        var situations: [SituationSpec] = []
        var logs: [LogSpec] = []
        var reminders: [ReminderSpec] = []
        // Date formatters are expensive to make – one set for the whole file (a history can have thousands of rows).
        var dates: DateParser?

        func ensurePractice(_ id: String, line: Int) -> String {
            if practices[id] == nil {
                practices[id] = PendingPractice(spec: PracticeSpec(id: id, title: humanTitle(from: id)), line: line, implicit: true)
                practiceOrder.append(id)
                issues.append(ImportIssue(line: line, severity: .warning, message: tr("Practice “\(id)” had no practice row – created it with default settings.",
                                                                                     "Übung „\(id)“ hatte keine Zeile vom Typ practice – mit Standardeinstellungen angelegt.")))
            }
            return id
        }

        for record in records[(headerIndex + 1)...] {
            func value(_ column: String) -> String {
                guard let i = columnIndex[column], i < record.fields.count else { return "" }
                return record.fields[i].trimmed
            }
            func rawValue(_ column: String) -> String {
                guard let i = columnIndex[column], i < record.fields.count else { return "" }
                return record.fields[i]
            }
            let line = record.line
            let typeText = value("type")
            if typeText.isEmpty && record.fields.allSatisfy({ $0.trimmed.isEmpty }) { continue }
            if typeText.hasPrefix("#") { continue }
            guard let type = RowType.parse(typeText) else {
                issues.append(ImportIssue(line: line, severity: .warning, message: tr("Skipped row with unknown type “\(typeText)”.", "Zeile mit unbekanntem Typ „\(typeText)“ übersprungen.")))
                continue
            }

            switch type {
            case .practice:
                let title = value("title")
                var id = value("practice_id").slug
                if id.isEmpty { id = title.slug }
                if id.isEmpty {
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Practice row without practice_id and title.", "Zeile vom Typ practice ohne practice_id und title.")))
                    continue
                }
                let kind = PracticeKind.parse(value("kind")) ?? .meditation
                if !value("kind").isEmpty && PracticeKind.parse(value("kind")) == nil {
                    let kindText = value("kind")
                    issues.append(ImportIssue(line: line, severity: .warning, message: tr("Unknown practice kind “\(kindText)” – using meditation.",
                                                                                          "Unbekannte Übungsart „\(kindText)“ – es wird meditation verwendet.")))
                }
                let breathText = value("breath")
                let breath = breathText.isEmpty ? nil : BreathPattern(string: breathText)
                if !breathText.isEmpty && breath == nil {
                    issues.append(ImportIssue(line: line, severity: .warning, message: tr("Could not read breathing pattern “\(breathText)”.", "Atemmuster „\(breathText)“ konnte nicht gelesen werden.")))
                }
                var spec = PracticeSpec(
                    id: id,
                    title: title.isEmpty ? humanTitle(from: id) : title,
                    subtitle: value("subtitle"),
                    summary: rawValue("text").trimmed,
                    kind: kind,
                    tags: list(value("tags")),
                    collections: list(value("collection")),
                    style: VoiceStyle.parse(value("style")),
                    voice: value("voice"),
                    soundscape: Soundscape.parse(value("soundscape")) ?? .silence,
                    palette: Palette.parse(value("color")),
                    symbol: value("symbol").isEmpty ? nil : value("symbol"),
                    priority: min(3, max(0, Int(value("priority")) ?? 0)),
                    favorite: false
                )
                if let fav = columnIndex["favorite"], fav < record.fields.count, isTruthy(record.fields[fav]) { spec.favorite = true }
                let target = TimeCode.parse(value("duration"))
                if let existing = practices[id] {
                    if existing.implicit {
                        var merged = PendingPractice(spec: spec, line: line, targetDuration: target, breath: breath)
                        merged.segments = existing.segments
                        practices[id] = merged
                    } else {
                        issues.append(ImportIssue(line: line, severity: .warning, message: tr("Practice “\(id)” is defined twice – the later row wins.", "Übung „\(id)“ ist doppelt definiert – die spätere Zeile gilt.")))
                        var merged = PendingPractice(spec: spec, line: line, targetDuration: target, breath: breath)
                        merged.segments = existing.segments
                        practices[id] = merged
                    }
                } else {
                    practices[id] = PendingPractice(spec: spec, line: line, targetDuration: target, breath: breath)
                    practiceOrder.append(id)
                }

            case .segment:
                let ref = value("practice_id").slug
                guard !ref.isEmpty else {
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Segment row without practice_id.", "Zeile vom Typ segment ohne practice_id.")))
                    continue
                }
                let id = ensurePractice(ref, line: line)
                let breathText = value("breath")
                let breath = breathText.isEmpty ? nil : BreathPattern(string: breathText)
                if !breathText.isEmpty && breath == nil {
                    issues.append(ImportIssue(line: line, severity: .warning, message: tr("Could not read breathing pattern “\(breathText)”.", "Atemmuster „\(breathText)“ konnte nicht gelesen werden.")))
                }
                var kind = SegmentKind.parse(value("kind"))
                if kind == nil {
                    if !value("kind").isEmpty {
                        let kindText = value("kind")
                        issues.append(ImportIssue(line: line, severity: .warning, message: tr("Unknown segment kind “\(kindText)” – using speak.",
                                                                                              "Unbekannte Abschnittsart „\(kindText)“ – es wird speak verwendet.")))
                    }
                    kind = breath != nil ? .breathe : .speak
                }
                let start = TimeCode.parse(value("start"))
                let end = TimeCode.parse(value("end"))
                var duration = TimeCode.parse(value("duration"))
                let startText = value("start"), endText = value("end")
                if duration == nil, let s = start, let e = end {
                    if e > s { duration = e - s }
                    else {
                        issues.append(ImportIssue(line: line, severity: .warning, message: tr("Segment ends before it starts (\(startText)–\(endText)).",
                                                                                              "Abschnitt endet, bevor er beginnt (\(startText)–\(endText)).")))
                    }
                }
                if !startText.isEmpty && start == nil {
                    issues.append(ImportIssue(line: line, severity: .warning, message: tr("Could not read start time “\(startText)”.", "Startzeit „\(startText)“ konnte nicht gelesen werden.")))
                }
                let segment = Segment(
                    kind: kind ?? .speak,
                    title: value("title"),
                    duration: duration ?? 0,
                    text: rawValue("text").trimmed,
                    caption: rawValue("caption").trimmed,
                    breath: breath,
                    bell: BellPlan(string: value("bell")),
                    style: VoiceStyle.parse(value("style"))
                )
                practices[id]?.segments.append(PendingSegment(line: line, start: start, duration: duration, segment: segment))

            case .cue:
                let ref = value("practice_id").slug
                guard !ref.isEmpty else {
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Cue row without practice_id.", "Zeile vom Typ cue ohne practice_id.")))
                    continue
                }
                guard let at = TimeCode.parse(value("start")) else {
                    issues.append(ImportIssue(line: line, severity: .warning, message: tr("Cue without a valid start time was skipped.", "Hinweis ohne gültige Startzeit übersprungen.")))
                    continue
                }
                let text = rawValue("text").trimmed
                guard !text.isEmpty else {
                    issues.append(ImportIssue(line: line, severity: .warning, message: tr("Cue without text was skipped.", "Hinweis ohne Text übersprungen.")))
                    continue
                }
                let id = ensurePractice(ref, line: line)
                cues.append((id, Cue(at: at, text: text), line))

            case .note:
                let ref = value("practice_id").slug
                guard !ref.isEmpty else {
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Note row without practice_id.", "Zeile vom Typ note ohne practice_id.")))
                    continue
                }
                let id = ensurePractice(ref, line: line)
                notes.append((id, PracticeNote(title: value("title"), text: rawValue("text").trimmed)))

            case .situation:
                let title = value("title")
                guard !title.isEmpty else {
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Situation row without title.", "Zeile vom Typ situation ohne title.")))
                    continue
                }
                let refs = list(value("practice_id")).map(\.slug).filter { !$0.isEmpty }
                situations.append(SituationSpec(
                    id: title.slug,
                    title: title,
                    detail: rawValue("text").trimmed,
                    symbol: value("symbol").isEmpty ? "lifepreserver" : value("symbol"),
                    palette: Palette.parse(value("color")) ?? .ember,
                    style: VoiceStyle.parse(value("style")),
                    practiceIDs: refs
                ))

            case .log:
                let parser = dates ?? DateParser(timeZone: .current)
                dates = parser
                guard let date = parser.date(from: value("date")) else {
                    let dateText = value("date")
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Log row needs a date like 2026-11-30T07:15 (got “\(dateText)”).",
                                                                                        "Zeile vom Typ log braucht ein Datum wie 2026-11-30T07:15 (gefunden: „\(dateText)“).")))
                    continue
                }
                var duration = TimeCode.parse(value("duration"))
                if duration == nil, let s = TimeCode.parse(value("start")), let e = TimeCode.parse(value("end")), e > s { duration = e - s }
                // A bare number in a log is almost always minutes ("12", "7.5" or – from a German spreadsheet – "7,5").
                let durationText = value("duration")
                if let d = duration, !durationText.contains(":"), Double(durationText.replacingOccurrences(of: ",", with: ".")) != nil { duration = d * 60 }
                guard let seconds = duration, seconds > 0 else {
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Log row needs a duration (minutes or m:ss).", "Zeile vom Typ log braucht eine Dauer (Minuten oder m:ss).")))
                    continue
                }
                let kind = PracticeKind.parse(value("kind")) ?? .meditation
                let title = value("title").isEmpty ? kind.title : value("title")
                logs.append(LogSpec(
                    date: date,
                    duration: seconds,
                    title: title,
                    kind: kind,
                    practiceID: value("practice_id").slug,
                    moodBefore: clampMood(value("mood_before")),
                    moodAfter: clampMood(value("mood_after")),
                    note: rawValue("text").trimmed,
                    source: LogSource.parse(value("source")) ?? defaultLogSource
                ))

            case .reminder:
                let ref = value("practice_id").slug
                let timeText = value("time").isEmpty ? value("start") : value("time")
                guard let clock = parseClockTime(timeText) else {
                    issues.append(ImportIssue(line: line, severity: .error, message: tr("Reminder needs a time like 07:30 (got “\(timeText)”).", "Erinnerung braucht eine Uhrzeit wie 07:30 (gefunden: „\(timeText)“).")))
                    continue
                }
                reminders.append(ReminderSpec(
                    practiceID: ref,
                    title: value("title"),
                    weekdays: ReminderSpec.parseWeekdays(value("weekdays")),
                    hour: clock.0,
                    minute: clock.1
                ))
            }
        }

        // Resolve practices.
        var resolved: [PracticeSpec] = []
        for id in practiceOrder {
            guard var pending = practices[id] else { continue }
            var spec = pending.spec
            spec.segments = resolveSegments(&pending, issues: &issues)
            spec.cues = cues.filter { $0.0 == id }.map(\.1).sorted { $0.at < $1.at }
            spec.notes = notes.filter { $0.0 == id }.map(\.1)
            let title = spec.title
            if spec.segments.isEmpty {
                spec.segments = defaultSegments(for: pending)
                let length = TimeCode.short(spec.duration)
                let kindTitle = spec.segments.first?.kind.title ?? ""
                issues.append(ImportIssue(line: pending.line, severity: .warning, message: tr("“\(title)” has no segments – created a \(length) \(kindTitle.lowercased()) segment.",
                                                                                              "„\(title)“ hat keine Abschnitte – ein Abschnitt „\(kindTitle)“ (\(length)) wurde angelegt.")))
            }
            if let target = pending.targetDuration, abs(target - spec.duration) > 5, !pending.segments.isEmpty {
                let sum = TimeCode.clock(spec.duration), expected = TimeCode.clock(target)
                issues.append(ImportIssue(line: pending.line, severity: .warning, message: tr("“\(title)”: segments add up to \(sum), the practice row says \(expected).",
                                                                                              "„\(title)“: Die Abschnitte ergeben \(sum), laut der Zeile vom Typ practice sind es \(expected).")))
            }
            for warning in PracticeValidator.warnings(for: spec) {
                let message = warning.message
                issues.append(ImportIssue(line: pending.line, severity: .warning, message: tr("“\(title)”: \(message)", "„\(title)“: \(message)")))
            }
            resolved.append(spec)
        }

        // Situations must point at known practices (from this file or already in the app).
        let known = Set(resolved.map(\.id))
        for situation in situations {
            for ref in situation.practiceIDs where !known.contains(ref) {
                let title = situation.title
                issues.append(ImportIssue(line: 0, severity: .warning, message: tr("Situation “\(title)” links to “\(ref)”, which is not in this file (fine if it already exists in Maria).",
                                                                                   "Situation „\(title)“ verweist auf „\(ref)“, das nicht in dieser Datei steht (kein Problem, wenn es in Maria schon existiert).")))
            }
        }

        let bundle = ImportBundle(practices: resolved, situations: situations, logs: logs, reminders: reminders)
        if bundle.isEmpty && !issues.contains(where: { $0.severity == .error }) {
            issues.append(ImportIssue(line: 0, severity: .error, message: tr("Nothing to import – no practice, situation, log or reminder rows found.",
                                                                       "Nichts zu importieren – keine Zeilen vom Typ practice, situation, log oder reminder gefunden.")))
        }
        return ImportResult(bundle: bundle, issues: issues)
    }

    private static func resolveSegments(_ pending: inout PendingPractice, issues: inout [ImportIssue]) -> [Segment] {
        var items = pending.segments
        guard !items.isEmpty else { return [] }
        let allHaveStart = items.allSatisfy { $0.start != nil }
        if allHaveStart {
            items.sort { ($0.start ?? 0) < ($1.start ?? 0) }
        }

        var result: [Segment] = []
        var cursor: TimeInterval = 0
        for (i, item) in items.enumerated() {
            var segment = item.segment
            let start = item.start ?? cursor
            if let s = item.start {
                if s > cursor + 0.5 {
                    // Fill the gap with silence so the timing in the file is honoured.
                    let gap = s - cursor
                    result.append(Segment(kind: .rest, title: tr("Silence", "Stille"), duration: gap))
                    let length = TimeCode.short(gap), title = segment.title
                    issues.append(ImportIssue(line: item.line, severity: .warning, message: tr("Gap of \(length) before “\(title)” – filled with silence.",
                                                                                               "Lücke von \(length) vor „\(title)“ – mit Stille gefüllt.")))
                } else if s < cursor - 0.5 {
                    let title = segment.title, from = TimeCode.clock(s), to = TimeCode.clock(cursor)
                    issues.append(ImportIssue(line: item.line, severity: .warning, message: tr("“\(title)” starts at \(from) and overlaps the previous segment – it was moved to \(to).",
                                                                                               "„\(title)“ beginnt bei \(from) und überschneidet sich mit dem vorherigen Abschnitt – verschoben auf \(to).")))
                }
            }
            var duration = item.duration
            if duration == nil {
                if i + 1 < items.count, let nextStart = items[i + 1].start, nextStart > start {
                    duration = nextStart - start
                } else if let target = pending.targetDuration, target > start {
                    duration = target - max(start, cursor)
                } else {
                    duration = 60
                    let title = segment.title
                    issues.append(ImportIssue(line: item.line, severity: .warning, message: tr("“\(title)” has no duration – using 1 min.", "„\(title)“ hat keine Dauer – es wird 1 Min. verwendet.")))
                }
            }
            segment.duration = max(0, duration ?? 0)
            if segment.kind == .breathe && segment.breath == nil {
                segment.breath = pending.breath
            }
            result.append(segment)
            cursor = max(cursor, start) + segment.duration
        }
        return result
    }

    private static func defaultSegments(for pending: PendingPractice) -> [Segment] {
        let spec = pending.spec
        let duration = pending.targetDuration ?? 600
        switch spec.kind {
        case .breathing:
            return [Segment(kind: .breathe, title: spec.title, duration: duration, text: spec.summary, breath: pending.breath ?? .coherent)]
        case .timer:
            return [Segment(kind: .timer, title: spec.title, duration: duration, bell: BellPlan(atStart: true))]
        default:
            if let breath = pending.breath {
                return [Segment(kind: .breathe, title: spec.title, duration: duration, text: spec.summary, breath: breath)]
            }
            return [Segment(kind: .speak, title: spec.title, duration: duration, text: spec.summary)]
        }
    }

    // MARK: Export

    public static func export(_ bundle: ImportBundle) -> String {
        var rows: [[String]] = [header]
        func row(_ values: [String: String]) -> [String] {
            header.map { values[$0] ?? "" }
        }

        for practice in bundle.practices {
            rows.append(row([
                "type": "practice",
                "practice_id": practice.id,
                "title": practice.title,
                "subtitle": practice.subtitle,
                "kind": practice.kind.rawValue,
                "duration": TimeCode.clock(practice.duration),
                "text": practice.summary,
                "style": practice.style.rawValue,
                "voice": practice.voice,
                "soundscape": practice.soundscape.rawValue,
                "tags": practice.tags.joined(separator: ";"),
                "collection": practice.collections.joined(separator: ";"),
                "symbol": practice.symbol,
                "color": practice.palette.rawValue,
                "priority": practice.priority > 0 ? String(practice.priority) : "",
            ]))
            let starts = practice.segmentStarts
            for (i, segment) in practice.segments.enumerated() {
                rows.append(row([
                    "type": "segment",
                    "practice_id": practice.id,
                    "title": segment.title,
                    "kind": segment.kind.rawValue,
                    "start": TimeCode.clock(starts[i]),
                    "end": TimeCode.clock(starts[i] + segment.duration),
                    "text": segment.text,
                    "caption": segment.caption,
                    "breath": segment.breath?.notation ?? "",
                    "bell": segment.bell.notation,
                    "style": segment.style?.rawValue ?? "",
                ]))
            }
            for cue in practice.cues {
                rows.append(row([
                    "type": "cue",
                    "practice_id": practice.id,
                    "start": TimeCode.clock(cue.at),
                    "text": cue.text,
                ]))
            }
            for note in practice.notes {
                rows.append(row([
                    "type": "note",
                    "practice_id": practice.id,
                    "title": note.title,
                    "text": note.text,
                ]))
            }
        }

        for situation in bundle.situations {
            rows.append(row([
                "type": "situation",
                "practice_id": situation.practiceIDs.joined(separator: ";"),
                "title": situation.title,
                "text": situation.detail,
                "style": situation.style?.rawValue ?? "",
                "symbol": situation.symbol,
                "color": situation.palette.rawValue,
            ]))
        }

        for reminder in bundle.reminders {
            rows.append(row([
                "type": "reminder",
                "practice_id": reminder.practiceID,
                "title": reminder.title,
                "weekdays": reminder.weekdayNotation,
                "time": String(format: "%02d:%02d", reminder.hour, reminder.minute),
            ]))
        }

        for log in bundle.logs {
            rows.append(row([
                "type": "log",
                "practice_id": log.practiceID,
                "title": log.title,
                "kind": log.kind.rawValue,
                "duration": TimeCode.clock(log.duration),
                "text": log.note,
                "date": formatDate(log.date),
                "mood_before": log.moodBefore > 0 ? String(log.moodBefore) : "",
                "mood_after": log.moodAfter > 0 ? String(log.moodAfter) : "",
                "source": log.source.rawValue,
            ]))
        }
        return CSV.serialize(rows)
    }

    // MARK: Helpers

    static func list(_ raw: String) -> [String] {
        raw.split(whereSeparator: { $0 == ";" || $0 == "|" || $0 == "," })
            .map { String($0).trimmed }
            .filter { !$0.isEmpty }
    }

    static func humanTitle(from id: String) -> String {
        id.split(whereSeparator: { $0 == "-" || $0 == "_" }).map { $0.capitalized }.joined(separator: " ")
    }

    static func isTruthy(_ raw: String) -> Bool {
        ["1", "yes", "true", "y", "x", "ja"].contains(raw.normalizedKey)
    }

    static func clampMood(_ raw: String) -> Int {
        guard let v = Int(raw.trimmed) else { return 0 }
        return min(5, max(0, v))
    }

    static func parseClockTime(_ raw: String) -> (Int, Int)? {
        let text = raw.trimmed.lowercased().replacingOccurrences(of: ".", with: ":")
            .replacingOccurrences(of: "uhr", with: "").trimmed
        guard !text.isEmpty else { return nil }
        let isPM = text.hasSuffix("pm")
        let isAM = text.hasSuffix("am")
        let core = text.replacingOccurrences(of: "pm", with: "").replacingOccurrences(of: "am", with: "").trimmed
        let parts = core.split(separator: ":").map { Int(String($0).trimmed) }
        guard let first = parts.first, var hour = first else { return nil }
        var minute = 0
        if parts.count > 1 {
            guard let m = parts[1] else { return nil }
            minute = m
        }
        if isPM && hour < 12 { hour += 12 }
        if isAM && hour == 12 { hour = 0 }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return (hour, minute)
    }

    private static let dateFormats = [
        "yyyy-MM-dd'T'HH:mm:ssXXXXX",
        "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
        "yyyy-MM-dd'T'HH:mm:ss",
        "yyyy-MM-dd'T'HH:mm:ss.SSS",
        "yyyy-MM-dd'T'HH:mm",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd HH:mm",
        "yyyy-MM-dd",
        "yyyy/MM/dd HH:mm",
        "yyyy/MM/dd",
        "dd.MM.yyyy HH:mm:ss",
        "dd.MM.yyyy HH:mm",
        "dd.MM.yyyy",
    ]

    public static func parseDate(_ raw: String, timeZone: TimeZone = .current) -> Date? {
        DateParser(timeZone: timeZone).date(from: raw)
    }

    /// Local time with its UTC offset ("2026-11-30T07:15:00+01:00"), so an exported journal comes back at the
    /// same moment on a device in another time zone (and is recognised as already imported).
    public static func formatDate(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = makeDateFormatter(timeZone: timeZone)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return formatter.string(from: date)
    }

    static func makeDateFormatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        return formatter
    }

    /// Reads the date formats above; make one per import and reuse it for every row.
    final class DateParser {
        private let formatters: [DateFormatter]

        init(timeZone: TimeZone) {
            formatters = MariaCSV.dateFormats.map { format in
                let formatter = MariaCSV.makeDateFormatter(timeZone: timeZone)
                formatter.dateFormat = format
                return formatter
            }
        }

        func date(from raw: String) -> Date? {
            let text = raw.trimmed.replacingOccurrences(of: "Z", with: "+00:00")
            guard !text.isEmpty else { return nil }
            for formatter in formatters {
                if let date = formatter.date(from: text) { return date }
            }
            return nil
        }
    }
}
