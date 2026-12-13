import Foundation

// Maria's side of the Binisoft exchange (format v1, docs/THALIA_EXCHANGE.md): which facts Maria delivers to
// Thalia and how the files in <App Group>/Maria/exchange are kept in step. Foundation only, tested on Linux.
// The format itself (ExchangeFormat.swift) is Thalia's reference file, copied verbatim.

/// A journal entry as the exchange sees it – plain values, taken from `SessionLog` on the main actor.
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

    public init(uuid: String, startedAt: Date, durationSeconds: Double, kindRaw: String, title: String = "",
                completed: Bool = true, sourceRaw: String = LogSource.maria.rawValue) {
        self.uuid = uuid
        self.startedAt = startedAt
        self.durationSeconds = durationSeconds
        self.kindRaw = kindRaw
        self.title = title
        self.completed = completed
        self.sourceRaw = sourceRaw
    }
}

/// What Maria delivers: one `habit.done` per completed session (`ref` = `kind-<kindRaw>`) and one `value`
/// per day with the metric `mindful_min` (minutes of completed sessions, sleep sounds excluded).
public enum MariaExchange {
    public static let appName = "Maria"
    /// "maria"
    public static let source = BinisoftExchange.sourceID(appName)
    public static let mindfulMetric = "mindful_min"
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

    /// The facts per day ("2026-11-22") – the day of a session is the calendar day of its start in `timeZone`.
    public static func facts(from sessions: [MariaExchangeSession], timeZone: TimeZone = .current) -> [String: [ExchangeFact]] {
        var byDay: [String: [ExchangeFact]] = [:]
        var minutes: [String: Double] = [:]
        for session in sessions where delivers(session) {
            let day = ExchangeDate.day(session.startedAt, timeZone: timeZone)
            let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
            byDay[day, default: []].append(ExchangeFact(
                id: "session-" + session.uuid,
                kind: ExchangeKind.habitDone.rawValue,
                ref: ref(forKind: session.kindRaw),
                refTitle: kindTitle(session.kindRaw),
                title: title.isEmpty ? nil : title,
                at: ExchangeDate.string(session.startedAt, timeZone: timeZone),
                origin: .app
            ))
            if !kindsWithoutMinutes.contains(session.kindRaw), session.durationSeconds > 0 {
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
                unit: metric?.unit ?? "min",
                metric: mindfulMetric,
                origin: .app
            ))
        }
        return byDay.mapValues(ThaliaExchangeWriter.sorted)
    }
}

/// Writes the day files (format v1) and `source.json` into `appFolder` = <Group>/Maria.
public enum ThaliaExchangeWriter {
    /// The fixed order of a day's facts: by `at`, then `id` – every device writes the same bytes.
    public static func sorted(_ facts: [ExchangeFact]) -> [ExchangeFact] {
        facts.sorted { ($0.at ?? "", $0.id) < ($1.at ?? "", $1.id) }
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
