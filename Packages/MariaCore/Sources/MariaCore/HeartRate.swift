import Foundation

// Heart rate during a watch session: what it was at the start, at the end, on average – and what that suggests.
// The readings stay on the watch (Health data never goes to iCloud); only your mood and note reach the journal.

/// One reading: seconds since the session started (negative during the countdown) and beats per minute.
public struct HeartRateSample: Codable, Equatable, Sendable {
    public var t: TimeInterval
    public var bpm: Double

    public init(t: TimeInterval, bpm: Double) {
        self.t = t
        self.bpm = bpm
    }
}

/// The heart rate of one session.
public struct HeartRateSummary: Codable, Equatable, Sendable {
    /// Beats per minute at the beginning (median of the first readings).
    public var start: Int
    /// Beats per minute at the end (median of the last readings).
    public var end: Int
    public var average: Int
    public var low: Int
    public var high: Int
    /// Up to `chartPoints` readings for the curve.
    public var samples: [HeartRateSample]

    public static let chartPoints = 60

    /// End minus start – negative = calmer.
    public var change: Int { end - start }

    /// nil with fewer than two readings. `window`: how many seconds at the start and the end count as "start"/"end".
    public static func make(_ readings: [HeartRateSample], duration: TimeInterval, window: TimeInterval = 20) -> HeartRateSummary? {
        let valid = readings.filter { $0.t.isFinite && $0.bpm.isFinite && $0.bpm >= 25 && $0.bpm <= 250 }.sorted { $0.t < $1.t }
        guard valid.count >= 2, let first = valid.first, let last = valid.last else { return nil }
        let opening = valid.filter { $0.t <= first.t + window && $0.t <= max(window, 0) }
        let closing = valid.filter { $0.t >= max(duration, last.t) - window }
        let start = median(opening.isEmpty ? [first.bpm] : opening.map(\.bpm))
        let end = median(closing.isEmpty ? [last.bpm] : closing.map(\.bpm))
        let values = valid.map(\.bpm)
        let average = values.reduce(0, +) / Double(values.count)
        return HeartRateSummary(
            start: Int(start.rounded()),
            end: Int(end.rounded()),
            average: Int(average.rounded()),
            low: Int((values.min() ?? average).rounded()),
            high: Int((values.max() ?? average).rounded()),
            samples: downsample(valid, to: chartPoints)
        )
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    /// Averages neighbouring readings so the curve keeps its shape with at most `count` points.
    static func downsample(_ samples: [HeartRateSample], to count: Int) -> [HeartRateSample] {
        guard samples.count > count, count > 0 else { return samples }
        let size = Double(samples.count) / Double(count)
        return (0..<count).map { i in
            let from = Int((Double(i) * size).rounded(.down))
            let to = max(from + 1, min(samples.count, Int((Double(i + 1) * size).rounded(.down))))
            let bucket = samples[from..<to]
            let t = bucket.map(\.t).reduce(0, +) / Double(bucket.count)
            let bpm = bucket.map(\.bpm).reduce(0, +) / Double(bucket.count)
            return HeartRateSample(t: t, bpm: bpm)
        }
    }
}

/// A short, research-based suggestion after a session.
public struct SessionAdvice: Equatable, Sendable {
    public var headline: String
    public var detail: String
    /// A built-in practice to try next time (seed id), if any.
    public var practiceID: String?

    public init(headline: String, detail: String, practiceID: String? = nil) {
        self.headline = headline
        self.detail = detail
        self.practiceID = practiceID
    }
}

/// What the pulse and your mood after a session suggest – worded as "can", never as a promise. Slow breathing with
/// long exhales can lower the heart rate through the vagus nerve (Zaccaro et al., 2018); cyclic sighing lifted mood in a month-long study
/// (Balban et al., 2023); about six breaths a minute is the resonance rate for most adults (Lehrer & Gevirtz, 2014).
public enum SessionCoach {
    public static func advice(heartRate: HeartRateSummary?, moodAfter: Int, activating: Bool = false) -> SessionAdvice {
        if moodAfter == Mood.heavy.rawValue || moodAfter == Mood.low.rawValue {
            return SessionAdvice(
                headline: tr("Be gentle with yourself", "Sei sanft mit dir"),
                detail: tr("You can stop here. If you like: two short inhales, one long exhale – in a month-long study this lifted mood (Balban et al., 2023).",
                           "Du kannst hier aufhören. Wenn du magst: zweimal kurz einatmen, einmal lang ausatmen – in einer Studie hob das über einen Monat die Stimmung (Balban et al., 2023)."),
                practiceID: "cyclic-sighing"
            )
        }
        guard let heartRate else {
            return SessionAdvice(
                headline: tr("Session finished", "Sitzung beendet"),
                detail: tr("Short, regular sessions are often easier to keep up than rare long ones.",
                           "Kurze, regelmäßige Sitzungen sind oft leichter beizubehalten als seltene lange.")
            )
        }
        let drop = -heartRate.change
        if drop >= 5 {
            return SessionAdvice(
                headline: tr("Your pulse dropped by \(drop)", "Dein Puls ist um \(drop) gesunken"),
                detail: tr("Your pulse fell during the session. Slow breathing with long exhales can calm the heart through the vagus nerve (Zaccaro et al., 2018).",
                           "Dein Puls ist während der Sitzung gesunken. Langsames Atmen mit langer Ausatmung kann das Herz über den Vagusnerv beruhigen (Zaccaro et al., 2018).")
            )
        }
        if drop >= 2 {
            return SessionAdvice(
                headline: tr("A little calmer", "Etwas ruhiger"),
                detail: tr("Make the exhale longer than the inhale – about six breaths a minute is the calmest rhythm for most people (Lehrer & Gevirtz, 2014).",
                           "Mach die Ausatmung länger als die Einatmung – etwa sechs Atemzüge pro Minute sind für die meisten der ruhigste Rhythmus (Lehrer & Gevirtz, 2014)."),
                practiceID: "coherent-breathing"
            )
        }
        if drop <= -3 {
            if activating {
                return SessionAdvice(
                    headline: tr("Energised", "Aktiviert"),
                    detail: tr("A higher pulse is normal after activating breathing. Finish with a few slow breaths if you want to settle.",
                               "Ein höherer Puls ist nach aktivierender Atmung normal. Ein paar langsame Atemzüge zum Schluss, wenn du runterkommen willst.")
                )
            }
            return SessionAdvice(
                headline: tr("Your pulse went up", "Dein Puls ist gestiegen"),
                detail: tr("Moving, talking or a busy mind raise it. Next time try a longer exhale: in for 4, out for 8.",
                           "Bewegung, Reden oder ein voller Kopf heben ihn. Probier nächstes Mal eine längere Ausatmung: 4 ein, 8 aus."),
                practiceID: "relax-478"
            )
        }
        return SessionAdvice(
            headline: tr("Steady", "Gleichmäßig"),
            detail: tr("Your pulse stayed even. For a deeper calm, slow down to about six breaths a minute (Lehrer & Gevirtz, 2014).",
                       "Dein Puls blieb gleich. Für mehr Ruhe verlangsame auf etwa sechs Atemzüge pro Minute (Lehrer & Gevirtz, 2014)."),
            practiceID: "coherent-breathing"
        )
    }
}
