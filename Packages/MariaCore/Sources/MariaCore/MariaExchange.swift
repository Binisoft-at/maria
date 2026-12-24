import Foundation

// Maria's side of the Binisoft exchange (format v1, docs/THALIA_EXCHANGE.md): which facts Maria delivers to
// Thalia and Hera and how the files in <App Group>/Maria/exchange are kept in step. Foundation only, tested on Linux.
// The format itself (ExchangeFormat.swift) is Thalia's reference file, copied verbatim.

/// A journal entry as the exchange sees it – plain values, taken from `SessionLog` on the main actor.
/// It has no note on purpose: notes never go out.
public struct MariaExchangeSession: Equatable, Sendable {
    /// The synced `uuid` of the log – the same on every device.
    public var uuid: String
    public var startedAt: Date
    public var durationSeconds: Double
    public var kindRaw: String
    public var title: String
    public var completed: Bool
    /// `LogSource` raw value ("maria", "watch", "insight_timer" …).
    public var sourceRaw: String
    /// The mood chosen before the session, 1 (heavy) … 5 (bright); 0 = none chosen.
    public var moodBefore: Int
    /// The mood chosen after the session, 1 … 5; 0 = none chosen.
    public var moodAfter: Int

    public init(uuid: String, startedAt: Date, durationSeconds: Double, kindRaw: String, title: String = "",
                completed: Bool = true, sourceRaw: String = LogSource.maria.rawValue, moodBefore: Int = 0, moodAfter: Int = 0) {
        self.uuid = uuid
        self.startedAt = startedAt
        self.durationSeconds = durationSeconds
        self.kindRaw = kindRaw
        self.title = title
        self.completed = completed
        self.sourceRaw = sourceRaw
        self.moodBefore = moodBefore
        self.moodAfter = moodAfter
    }
}

/// The finished Mind and Soul numbers of one calendar day, as every device delivers them (0…100; nil = not enough
/// data that day – never sent as 0). Worked out on the device from what the person records in Maria, nothing from
/// Apple Health, no text.
public struct MariaExchangeScore: Equatable, Sendable {
    /// "2026-11-22"
    public var day: String
    public var mind: Int?
    public var soul: Int?

    public init(day: String, mind: Int?, soul: Int?) {
        self.day = day
        self.mind = mind
        self.soul = soul
    }
}

/// What Maria delivers:
/// - one `habit.done` per completed session (`ref` = `kind-<kindRaw>`, `value` = its minutes, `unit` "min"),
/// - `mood_before` / `mood_after` per session when a mood was chosen (`value` 1…5, `ref` = the session's ref),
/// - one `value` per day with the metric `mindful_min` (minutes of completed sessions, sleep and routine left out),
/// - one `value` per day each for `mind_score` and `soul_score` (0…100) when the number is known.
/// Thalia uses `habit.done` and `mindful_min`; the other metrics are for Hera (Thalia keeps them as unknown).
public enum MariaExchange {
    public static let appName = "Maria"
    /// "maria"
    public static let source = BinisoftExchange.sourceID(appName)
    public static let mindfulMetric = "mindful_min"
    /// The mood before a session, 1 (heavy) … 5 (bright) – `at` = the start.
    public static let moodBeforeMetric = "mood_before"
    /// The mood after a session, 1 … 5 – `at` = the end (start + duration).
    public static let moodAfterMetric = "mood_after"
    /// The day's Mind number (0…100, Maria's own estimate over the last 7 days – no diagnosis).
    public static let mindScoreMetric = "mind_score"
    /// The day's Soul number (0…100, Maria's own estimate over the last 7 days – no diagnosis).
    public static let soulScoreMetric = "soul_score"
    /// The unit of the minutes on `habit.done` and `mindful_min`.
    public static let minutesUnit = "min"
    /// Fixed German titles, as Thalia and Hera show them – whatever language Maria itself uses.
    public static let moodBeforeTitle = "Stimmung davor"
    public static let moodAfterTitle = "Stimmung danach"
    public static let mindScoreTitle = "Mind-Wert"
    public static let soulScoreTitle = "Soul-Wert"
    /// The mood scale of a session (`SessionLog.moodBefore/moodAfter`); anything else counts as "none chosen".
    public static let moodRange = 1...5
    /// The score scale; numbers outside are clamped.
    public static let scoreRange = 0...100
    /// Kinds that are no practice (sleep sounds run for hours) or not mindfulness as a whole (a morning routine with
    /// cold shower and teeth) – they count as sessions, not as minutes.
    public static let kindsWithoutMinutes: Set<String> = [PracticeKind.sleep.rawValue, PracticeKind.routine.rawValue]
    /// Sources that would mean Apple Health – never delivered (Maria only writes to Health, it never reads).
    public static let healthSources: Set<String> = ["health", "apple_health", "healthkit"]

    /// The German name of a kind, as Thalia shows it – fixed, whatever language Maria itself uses.
    public static func title(of kind: PracticeKind) -> String {
        switch kind {
        case .meditation: return "Meditation"
        case .breathing: return "Atmung"
        case .mindfulness: return "Achtsamkeit"
        case .bodyScan: return "Body-Scan"
        case .prayer: return "Gebet"
        case .breakProtocol: return "Pause"
        case .anchor: return "Anker"
        case .sleep: return "Schlaf"
        case .focus: return "Fokus"
        case .movement: return "Bewegung"
        case .timer: return "Timer"
        case .visualization: return "Visualisierung"
        case .routine: return "Routine"
        case .custom: return "Eigene Übung"
        }
    }

    /// The title for a raw kind; a kind this version doesn't know keeps its raw value.
    public static func kindTitle(_ raw: String) -> String {
        PracticeKind(rawValue: raw).map(title(of:)) ?? raw
    }

    /// "kind-meditation"
    public static func ref(forKind raw: String) -> String { "kind-" + raw }

    /// Every kind, also those without a session yet, so Bini can link them in Thalia before the first one.
    public static var refs: [ExchangeRef] {
        PracticeKind.allCases.map { ExchangeRef(id: ref(forKind: $0.rawValue), title: title(of: $0), kind: "habit") }
    }

    /// `source.json`.
    public static func sourceInfo(appVersion: String, now: Date = Date(), timeZone: TimeZone = .current) -> ExchangeSourceInfo {
        ExchangeSourceInfo(source: source, app: appName, appVersion: appVersion,
                           generatedAt: ExchangeDate.string(now, timeZone: timeZone), refs: refs)
    }

    /// Whether a session becomes a fact at all: completed, and recorded in Maria (never from Apple Health).
    public static func delivers(_ session: MariaExchangeSession) -> Bool {
        session.completed && !healthSources.contains(session.sourceRaw.lowercased())
    }

    /// A session's minutes with one decimal (125 s → 2.1); nil when that is not more than 0 (or not a number).
    public static func minutes(of session: MariaExchangeSession) -> Double? {
        let minutes = (session.durationSeconds / 60 * 10).rounded() / 10
        return minutes.isFinite && minutes > 0 ? minutes : nil
    }

    /// A chosen mood (1…5); nil for 0 (none) and anything outside the scale.
    public static func mood(_ value: Int) -> Int? {
        moodRange.contains(value) ? value : nil
    }

    /// The facts per day ("2026-11-22") – the day of a session is the calendar day of its start in `timeZone` (also
    /// for its `mood_after` when the session ends after midnight). Scores go to their own day, also on days without a
    /// session; a score of nil gives no fact, an invalid day is left out. The same input in any order gives the same
    /// facts in the same order.
    public static func facts(from sessions: [MariaExchangeSession], scores: [MariaExchangeScore] = [],
                             timeZone: TimeZone = .current) -> [String: [ExchangeFact]] {
        var byDay: [String: [ExchangeFact]] = [:]
        var minutes: [String: Double] = [:]
        for session in sessions where delivers(session) {
            let day = ExchangeDate.day(session.startedAt, timeZone: timeZone)
            let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let kindRef = ref(forKind: session.kindRaw)
            let kindName = kindTitle(session.kindRaw)
            let sessionMinutes = Self.minutes(of: session)
            byDay[day, default: []].append(ExchangeFact(
                id: "session-" + session.uuid,
                kind: ExchangeKind.habitDone.rawValue,
                ref: kindRef,
                refTitle: kindName,
                title: title.isEmpty ? nil : title,
                value: sessionMinutes,
                unit: sessionMinutes == nil ? nil : minutesUnit,
                at: ExchangeDate.string(session.startedAt, timeZone: timeZone),
                origin: .app
            ))
            if let before = mood(session.moodBefore) {
                byDay[day, default: []].append(moodFact(moodBeforeMetric, title: moodBeforeTitle, value: before, session: session,
                                                        ref: kindRef, refTitle: kindName, at: session.startedAt, timeZone: timeZone))
            }
            if let after = mood(session.moodAfter) {
                let end = session.startedAt.addingTimeInterval(session.durationSeconds.isFinite ? max(0, session.durationSeconds) : 0)
                byDay[day, default: []].append(moodFact(moodAfterMetric, title: moodAfterTitle, value: after, session: session,
                                                        ref: kindRef, refTitle: kindName, at: end, timeZone: timeZone))
            }
            if !kindsWithoutMinutes.contains(session.kindRaw), session.durationSeconds.isFinite, session.durationSeconds > 0 {
                minutes[day, default: 0] += session.durationSeconds / 60
            }
        }
        let metric = ExchangeMetric.named(mindfulMetric)
        for (day, total) in minutes {
            let rounded = (total * 10).rounded() / 10
            guard rounded > 0 else { continue }
            byDay[day, default: []].append(ExchangeFact(
                id: mindfulMetric + "-" + day,
                kind: ExchangeKind.value.rawValue,
                ref: mindfulMetric,
                refTitle: metric?.title ?? "Achtsame Minuten",
                value: rounded,
                unit: metric?.unit ?? minutesUnit,
                metric: mindfulMetric,
                origin: .app
            ))
        }
        for (day, score) in dayScores(scores) {
            if let mind = score.mind {
                byDay[day, default: []].append(scoreFact(mindScoreMetric, title: mindScoreTitle, value: mind, day: day))
            }
            if let soul = score.soul {
                byDay[day, default: []].append(scoreFact(soulScoreMetric, title: soulScoreTitle, value: soul, day: day))
            }
        }
        return byDay.mapValues(ThaliaExchangeWriter.sorted)
    }

    /// The facts of the sessions alone (the call from before the scores).
    public static func facts(from sessions: [MariaExchangeSession], timeZone: TimeZone = .current) -> [String: [ExchangeFact]] {
        facts(from: sessions, scores: [], timeZone: timeZone)
    }

    /// One score per valid day, clamped to 0…100. Two entries for the same day (which shouldn't happen) keep the
    /// higher number per side, so the order of the list never matters.
    static func dayScores(_ scores: [MariaExchangeScore]) -> [String: (mind: Int?, soul: Int?)] {
        func clamp(_ value: Int?) -> Int? {
            value.map { min(max($0, scoreRange.lowerBound), scoreRange.upperBound) }
        }
        func higher(_ a: Int?, _ b: Int?) -> Int? {
            guard let a else { return b }
            guard let b else { return a }
            return max(a, b)
        }
        var result: [String: (mind: Int?, soul: Int?)] = [:]
        for score in scores {
            let day = score.day.trimmingCharacters(in: .whitespacesAndNewlines)
            guard BinisoftExchange.isDay(day) else { continue }
            let mind = clamp(score.mind), soul = clamp(score.soul)
            guard mind != nil || soul != nil else { continue }
            let old = result[day]
            result[day] = (higher(old?.mind, mind), higher(old?.soul, soul))
        }
        return result
    }

    private static func moodFact(_ metric: String, title: String, value: Int, session: MariaExchangeSession, ref: String,
                                 refTitle: String, at: Date, timeZone: TimeZone) -> ExchangeFact {
        ExchangeFact(
            id: metric + "-" + session.uuid,
            kind: ExchangeKind.value.rawValue,
            ref: ref,
            refTitle: refTitle,
            title: title,
            value: Double(value),
            metric: metric,
            at: ExchangeDate.string(at, timeZone: timeZone),
            origin: .app
        )
    }

    /// No `at`: a recalculation of the same number doesn't change the file. No unit (a 0…100 figure).
    private static func scoreFact(_ metric: String, title: String, value: Int, day: String) -> ExchangeFact {
        ExchangeFact(
            id: metric + "-" + day,
            kind: ExchangeKind.value.rawValue,
            ref: metric,
            refTitle: title,
            value: Double(value),
            metric: metric,
            origin: .app
        )
    }
}

/// Writes the day files (format v1) and `source.json` into `appFolder` = <Group>/Maria.
public enum ThaliaExchangeWriter {
    /// The fixed order of a day's facts: by `at` (facts without one first), then `id` – every device writes the same
    /// bytes. Two facts with the same `at` and `id` (which shouldn't happen) are ordered by their other fields.
    public static func sorted(_ facts: [ExchangeFact]) -> [ExchangeFact] {
        facts.sorted(by: precedes)
    }

    private static func precedes(_ a: ExchangeFact, _ b: ExchangeFact) -> Bool {
        let first: [String] = [a.at ?? "", a.id, a.kind, a.ref, a.refTitle, a.title ?? "", a.unit ?? "", a.metric ?? ""]
        let second: [String] = [b.at ?? "", b.id, b.kind, b.ref, b.refTitle, b.title ?? "", b.unit ?? "", b.metric ?? ""]
        if first != second { return first.lexicographicallyPrecedes(second) }
        let left: Double = a.value ?? -Double.infinity
        let right: Double = b.value ?? -Double.infinity
        return left < right
    }

    /// `facts`: every fact of the last 62 days from Maria's own synced store, by day ("2026-11-22").
    /// Writes only the days whose facts changed (a day that had a file and is now empty gets `"facts":[]`,
    /// a day that never had anything gets no file) and removes day files older than 62 days.
    /// true = something changed on disk.
    @discardableResult
    public static func sync(_ facts: [String: [ExchangeFact]], source: String, appFolder: URL, today: String,
                            now: Date = Date(), timeZone: TimeZone = .current) throws -> Bool {
        let manager = FileManager.default
        var changed = false
        for offset in 0...BinisoftExchange.keepDays {
            guard let day = BinisoftExchange.day(today, adding: -offset) else { continue }
            let url = BinisoftExchange.dayFileURL(appFolder: appFolder, day: day)
            let ordered = ThaliaExchangeWriter.sorted(facts[day] ?? [])
            let old = try? Data(contentsOf: url)
            if old == nil && ordered.isEmpty { continue }
            if let old, case .success(let read) = ExchangeReader.dayFile(old),
               let same = try? ExchangeDayFile(source: source, day: day, generatedAt: read.file.generatedAt,
                                               facts: ordered).encoded(),
               same == old { continue }
            let file = ExchangeDayFile(source: source, day: day, generatedAt: ExchangeDate.string(now, timeZone: timeZone),
                                       facts: ordered)
            try BinisoftExchange.write(file.encoded(), to: url)
            changed = true
        }
        let days = BinisoftExchange.daysFolder(appFolder: appFolder)
        let names = (try? manager.contentsOfDirectory(atPath: days.path)) ?? []
        for name in BinisoftExchange.expiredDayFiles(names, today: today) {
            try? manager.removeItem(at: days.appendingPathComponent(name))
            changed = true
        }
        return changed
    }

    /// `<appFolder>/exchange/source.json`
    public static func sourceURL(appFolder: URL) -> URL {
        BinisoftExchange.exchangeFolder(appFolder: appFolder).appendingPathComponent(BinisoftExchange.sourceFileName)
    }

    /// Writes `source.json` at once when the refs, the app or its version changed, otherwise at most once a
    /// day (the heartbeat Thalia shows as "last seen"). true = written.
    @discardableResult
    public static func writeSource(_ info: ExchangeSourceInfo, appFolder: URL, timeZone: TimeZone = .current) throws -> Bool {
        let url = sourceURL(appFolder: appFolder)
        if let old = try? Data(contentsOf: url), case .success(let read) = ExchangeReader.source(old),
           read.v == info.v, read.source == info.source, read.app == info.app, read.appVersion == info.appVersion,
           read.refs == info.refs, let last = read.generatedDate, let now = info.generatedDate,
           ExchangeDate.day(last, timeZone: timeZone) == ExchangeDate.day(now, timeZone: timeZone) {
            return false
        }
        try BinisoftExchange.write(BinisoftExchange.encode(info), to: url)
        return true
    }
}
