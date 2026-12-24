import Foundation

// Maria → Hera: the daily Mind and Soul score as one small file in the shared App Group,
// <group>/Maria/hera/score.json – the format agreed with Hera (the same file shape the other Binisoft apps use for
// their own scores, with kind "mind" and "soul" here). Device only, never iCloud. Numbers, short part names and one
// tip – never journal text, chat, notes or anything that sounds like a diagnosis.

/// One score of one kind on one day.
public struct HeraScoreEntry: Codable, Equatable, Sendable {
    public struct Part: Codable, Equatable, Sendable {
        public var id: String
        public var value: Int
        /// Share of this day's score in percent; the parts of one entry add up to 100.
        public var weight: Int
        public var en: String
        public var de: String
    }

    public struct Tip: Codable, Equatable, Sendable {
        public var en: String
        public var de: String
        public var url: String
    }

    /// "mind" or "soul".
    public var kind: String
    /// Local calendar day "yyyy-MM-dd".
    public var day: String
    /// 0…100, higher is better.
    public var value: Int
    /// "low", "medium" or "high".
    public var confidence: String?
    public var parts: [Part]?
    /// Only on the newest day of each kind.
    public var tip: Tip?
}

public struct HeraScoreDocument: Codable, Equatable, Sendable {
    public var v: Int
    public var source: String
    public var appVersion: String
    public var writtenAt: String
    public var scoreVersion: Int
    public var scores: [HeraScoreEntry]
}

public enum HeraScoreFile {
    public static let formatVersion = 1
    public static let source = "maria"
    /// <group>/Maria/hera/score.json
    public static let folderName = "hera"
    public static let fileName = "score.json"
    /// The file is only written while Hera's own folder <group>/Hera exists on this device.
    public static let heraFolderName = "Hera"
    /// Darwin notification posted after the file changed.
    public static let changedNotification = "at.binisoft.maria.hera.changed"
    public static let maxBytes = 128 * 1024
    public static let maxDays = 62
    /// Part names are at most this long in either language.
    public static let maxNameLength = 24
    /// Tips are at most this long in either language.
    public static let maxTipLength = 90

    /// <appFolder>/hera/score.json, where appFolder is <group>/Maria.
    public static func fileURL(appFolder: URL) -> URL {
        appFolder.appendingPathComponent(folderName, isDirectory: true).appendingPathComponent(fileName)
    }

    /// <group>/Hera next to <group>/Maria.
    public static func heraFolder(appFolder: URL) -> URL {
        appFolder.deletingLastPathComponent().appendingPathComponent(heraFolderName, isDirectory: true)
    }

    /// The entries for `reports`: at most one per kind and day (a later report for the same day wins), the last
    /// `maxDays` days up to the newest report, days without a value left out. Oldest first, mind before soul.
    public static func entries(from reports: [MindScoreReport]) -> [HeraScoreEntry] {
        var byDay: [String: MindScoreReport] = [:]
        for report in reports where isDay(report.day) { byDay[report.day] = report }
        let days = byDay.keys.sorted().suffix(maxDays)
        var entries: [HeraScoreEntry] = []
        for side in MindSide.allCases {
            let newest = days.last { byDay[$0]?[side].value != nil }
            for day in days {
                guard let report = byDay[day], let entry = entry(for: report[side], day: day, withTip: day == newest) else { continue }
                entries.append(entry)
            }
        }
        return entries.sorted { ($0.day, kindOrder($0.kind)) < ($1.day, kindOrder($1.kind)) }
    }

    /// The whole file, or nil when no day has a value (then the caller removes the file). Keeps under `maxBytes` by
    /// dropping the oldest days first.
    public static func encode(reports: [MindScoreReport], appVersion: String, writtenAt: Date,
                              timeZone: TimeZone = .current) -> Data? {
        var scores = entries(from: reports)
        guard !scores.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        while !scores.isEmpty {
            let document = HeraScoreDocument(v: formatVersion, source: source, appVersion: appVersion,
                                             writtenAt: ExchangeDate.string(writtenAt, timeZone: timeZone),
                                             scoreVersion: MindScoreReport.version, scores: scores)
            guard let data = try? encoder.encode(document) else { return nil }
            if data.count <= maxBytes { return data }
            let oldest = scores[0].day
            scores.removeAll { $0.day == oldest }
        }
        return nil
    }

    // MARK: - Pieces

    static func entry(for score: MindScore, day: String, withTip: Bool) -> HeraScoreEntry? {
        guard let value = score.value else { return nil }
        let parts = self.parts(of: score)
        return HeraScoreEntry(kind: score.side.rawValue, day: day, value: min(100, max(0, value)),
                              confidence: confidence(score.coverage), parts: parts.isEmpty ? nil : parts,
                              tip: withTip ? tip(for: score) : nil)
    }

    /// The parts that had data, with their share of the score in percent (largest remainder, so they add up to 100).
    static func parts(of score: MindScore) -> [HeraScoreEntry.Part] {
        let available = score.components.filter { $0.value != nil && $0.weight > 0 }
        let total = available.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return [] }
        let exact = available.map { $0.weight / total * 100 }
        var weights = exact.map { Int($0.rounded(.down)) }
        var missing = 100 - weights.reduce(0, +)
        let order = exact.indices.sorted { (exact[$0] - Double(weights[$0]), -$0) > (exact[$1] - Double(weights[$1]), -$1) }
        for index in order where missing > 0 {
            weights[index] += 1
            missing -= 1
        }
        return available.enumerated().map { index, component in
            let name = partName(component.id, fallback: component.title)
            return HeraScoreEntry.Part(id: component.id, value: min(100, max(0, component.value ?? 0)), weight: weights[index],
                                       en: name.en, de: name.de)
        }
    }

    static func confidence(_ coverage: Double) -> String {
        if coverage >= 0.8 { return "high" }
        if coverage >= 0.6 { return "medium" }
        return "low"
    }

    /// The one next step that would help this score most: a missing weekly check first (it fills several parts),
    /// otherwise the part with the most room to grow (weight × (100 − value)), ties in the engine's order.
    static func tip(for score: MindScore) -> HeraScoreEntry.Tip? {
        let weeklyParts: Set<String> = score.side == .mind ? ["weekly"] : ["connection", "values"]
        if score.components.contains(where: { weeklyParts.contains($0.id) && $0.value == nil }) {
            return tips["weekly"]
        }
        var best: (gain: Double, id: String)?
        for component in score.components {
            // A weekly check that is done can't be improved by doing it again: its Mind items (calm, energy, focus)
            // get the calm tip instead.
            let id = component.id == "weekly" ? "calm" : component.id
            guard let value = component.value, tips[id] != nil else { continue }
            let gain = component.weight * Double(100 - min(100, max(0, value)))
            if gain > (best?.gain ?? 0) { best = (gain, id) }
        }
        return best.flatMap { tips[$0.id] }
    }

    static func partName(_ id: String, fallback: String) -> (en: String, de: String) {
        if let name = partNames[id] { return name }
        let short = String(fallback.prefix(maxNameLength))
        return (short, short)
    }

    static let partNames: [String: (en: String, de: String)] = [
        "mood": ("Mood", "Stimmung"),
        "calm": ("Calm", "Ruhe"),
        "practice": ("Practice", "Übung"),
        "lift": ("Mood lift", "Wirkung der Übungen"),
        "rhythm": ("Morning routine", "Morgenroutine"),
        "goals": ("Goals", "Ziele"),
        "weekly": ("Weekly check", "Wochen-Check"),
        "meaning": ("Meaning", "Sinn"),
        "connection": ("Connection", "Verbundenheit"),
        "gratitude": ("Gratitude", "Dankbarkeit"),
        "values": ("Values", "Werte"),
        "stillness": ("Stillness & heart", "Stille & Herz"),
    ]

    /// Fixed tips; each url opens the step in Maria.
    static let tips: [String: HeraScoreEntry.Tip] = [
        "weekly": .init(en: "Take one minute for the weekly check in Maria.",
                        de: "Nimm dir eine Minute für den Wochen-Check in Maria.", url: "maria://mind/weekly"),
        "mood": .init(en: "Do a short check-in and the practice Maria suggests.",
                      de: "Mach einen kurzen Check-in und die Übung, die Maria vorschlägt.", url: "maria://checkin"),
        "calm": .init(en: "Three minutes of slow breathing calm a busy head.",
                      de: "Drei Minuten ruhiges Atmen beruhigen einen vollen Kopf.", url: "maria://breathe"),
        "practice": .init(en: "Plan one short practice for today.",
                          de: "Plane heute eine kurze Übung ein.", url: "maria://today"),
        "lift": .init(en: "Rate your mood before and after a practice.",
                      de: "Halte vor und nach einer Übung deine Stimmung fest.", url: "maria://today"),
        "rhythm": .init(en: "Start tomorrow with your morning routine.",
                        de: "Beginne morgen mit deiner Morgenroutine.", url: "maria://routine"),
        "goals": .init(en: "Write down one goal and the first small step.",
                       de: "Schreib ein Ziel und den ersten kleinen Schritt auf.", url: "maria://mind/profile"),
        "meaning": .init(en: "Write down what felt meaningful today.",
                         de: "Schreib auf, was sich heute sinnvoll angefühlt hat.", url: "maria://write"),
        "connection": .init(en: "Get in touch with someone who matters to you.",
                            de: "Melde dich bei jemandem, der dir wichtig ist.", url: "maria://write"),
        "gratitude": .init(en: "Write down three good things from today.",
                           de: "Schreib drei gute Dinge von heute auf.", url: "maria://write"),
        "values": .init(en: "Write down which value you want to live tomorrow.",
                        de: "Schreib auf, welchen Wert du morgen leben willst.", url: "maria://write"),
        "stillness": .init(en: "Take five quiet minutes for a heart practice.",
                           de: "Nimm dir fünf stille Minuten für eine Herzensübung.", url: "maria://today"),
    ]

    static func kindOrder(_ kind: String) -> Int { kind == MindSide.mind.rawValue ? 0 : 1 }

    static func isDay(_ day: String) -> Bool {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2 else { return false }
        return parts.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isNumber } }
    }
}
