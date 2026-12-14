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

/// What the pulse and your mood after a session suggest. Slow breathing with long exhales lowers the heart rate
/// through the vagus nerve (Zaccaro et al., 2018); cyclic sighing lifted mood most in a month-long study
/// (Balban et al., 2023); about six breaths a minute is the resonance rate for most adults (Lehrer & Gevirtz, 2014).
public enum SessionCoach {
    public static func advice(heartRate: HeartRateSummary?, moodAfter: Int, activating: Bool = false) -> SessionAdvice {
        if moodAfter == Mood.heavy.rawValue || moodAfter == Mood.low.rawValue {
            return SessionAdvice(
                headline: tr("Be gentle with yourself", "Sei sanft mit dir"),
                detail: tr("Two short inhales through the nose, one long exhale – five minutes of this lifted mood most in a month-long study (Balban et al., 2023).",
                           "Zwei kurze Atemzüge durch die Nase, ein langer aus – fünf Minuten davon haben in einer Studie über einen Monat die Stimmung am stärksten gehoben (Balban et al., 2023)."),
                practiceID: "physiological-sigh"
            )
        }
        guard let heartRate else {
            return SessionAdvice(
                headline: tr("Well done", "Gut gemacht"),
                detail: tr("The calming effect builds with practice: a few minutes every day does more than a long session once a week.",
                           "Die beruhigende Wirkung wächst mit der Übung: ein paar Minuten jeden Tag bringen mehr als eine lange Sitzung pro Woche.")
            )
        }
        let drop = -heartRate.change
        if drop >= 5 {
            return SessionAdvice(
                headline: tr("Your pulse dropped by \(drop)", "Dein Puls ist um \(drop) gesunken"),
                detail: tr("Your body switched to rest. Slow breathing with long exhales calms the heart through the vagus nerve (Zaccaro et al., 2018).",
                           "Dein Körper hat auf Ruhe umgeschaltet. Langsames Atmen mit langer Ausatmung beruhigt das Herz über den Vagusnerv (Zaccaro et al., 2018).")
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
