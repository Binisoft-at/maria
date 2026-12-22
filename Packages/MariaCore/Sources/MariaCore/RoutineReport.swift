import Foundation

// After a routine: what you did (hard facts) and what that probably did for body and mind (soft facts, with sources).
// The pulse only appears when the watch measured it; it is never stored with the run.

/// What happened in one step.
public struct RoutineStepResult: Codable, Hashable, Sendable, Identifiable {
    public enum Status: String, Codable, Sendable {
        case done
        case skipped
    }

    public var stepID: String
    public var kind: RoutineStepKind
    public var effect: RoutineEffect
    public var title: String
    /// Seconds since the routine started.
    public var start: TimeInterval
    /// Active seconds (without pauses).
    public var seconds: TimeInterval
    /// The timer's or challenge's target.
    public var target: TimeInterval?
    public var status: Status
    /// Breathing: breaths taken.
    public var breaths: Int
    /// Breathing: seconds held per round.
    public var holds: [TimeInterval]

    public var id: String { stepID }
    public var isDone: Bool { status == .done }

    public init(stepID: String, kind: RoutineStepKind, effect: RoutineEffect, title: String, start: TimeInterval, seconds: TimeInterval, target: TimeInterval? = nil, status: Status, breaths: Int = 0, holds: [TimeInterval] = []) {
        self.stepID = stepID
        self.kind = kind
        self.effect = effect
        self.title = title
        self.start = start
        self.seconds = seconds
        self.target = target
        self.status = status
        self.breaths = breaths
        self.holds = holds
    }

    enum CodingKeys: String, CodingKey { case stepID, kind, effect, title, start, seconds, target, status, breaths, holds }

    /// Lenient like the routine itself: one unknown value (a step kind from a newer version) must not make the
    /// whole run history unreadable – the history is rewritten from what was read.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stepID = c.routineValue(.stepID, default: "")
        kind = c.routineValue(.kind, default: .check)
        effect = c.routineValue(.effect, default: .other)
        title = c.routineValue(.title, default: "")
        start = c.routineValue(.start, default: TimeInterval(0))
        seconds = c.routineValue(.seconds, default: TimeInterval(0))
        target = try? c.decodeIfPresent(TimeInterval.self, forKey: .target)
        status = c.routineValue(.status, default: .done)
        breaths = c.routineValue(.breaths, default: 0)
        holds = c.routineValue(.holds, default: [])
    }
}

/// One run through a routine (kept on the device for records; the journal gets a session for the streak).
public struct RoutineRun: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var routineID: String
    public var startedAt: Date
    /// Active seconds of the whole routine (without pauses).
    public var seconds: TimeInterval
    public var steps: [RoutineStepResult]
    public var device: String

    public init(id: UUID = UUID(), routineID: String, startedAt: Date, seconds: TimeInterval, steps: [RoutineStepResult], device: String = "") {
        self.id = id
        self.routineID = routineID
        self.startedAt = startedAt
        self.seconds = seconds
        self.steps = steps
        self.device = device
    }

    enum CodingKeys: String, CodingKey { case id, routineID, startedAt, seconds, steps, device }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.routineValue(.id, default: UUID())
        routineID = c.routineValue(.routineID, default: Routine.morningID)
        startedAt = c.routineValue(.startedAt, default: Date.distantPast)
        seconds = c.routineValue(.seconds, default: TimeInterval(0))
        steps = c.routineValue(.steps, default: [])
        device = c.routineValue(.device, default: "")
    }

    public var doneCount: Int { steps.filter(\.isDone).count }

    /// The first finished step with this effect.
    public func done(_ effect: RoutineEffect) -> RoutineStepResult? {
        steps.first { $0.effect == effect && $0.isDone }
    }
}

/// Personal bests across earlier runs – plank and cold only.
public struct RoutineBests: Codable, Equatable, Sendable {
    public var plank: TimeInterval
    public var cold: TimeInterval
    /// Stays 0 when worked out from runs: holding the breath longer is never a goal, so no screen (iPhone or watch,
    /// running or summary) can show a breath-hold record. The property stays so existing callers keep compiling.
    public var hold: TimeInterval

    public init(plank: TimeInterval = 0, cold: TimeInterval = 0, hold: TimeInterval = 0) {
        self.plank = plank
        self.cold = cold
        self.hold = hold
    }

    public static func from(_ runs: [RoutineRun]) -> RoutineBests {
        var best = RoutineBests()
        for run in runs {
            for step in run.steps where step.isDone {
                switch step.effect {
                case .plank: best.plank = max(best.plank, step.seconds)
                case .cold: best.cold = max(best.cold, step.seconds)
                default: break // a breath hold is no record (see `hold`)
                }
            }
        }
        return best
    }
}

/// Average and highest pulse during one step.
public struct StepPulse: Equatable, Sendable {
    public var average: Int
    public var peak: Int

    public init(average: Int, peak: Int) {
        self.average = average
        self.peak = peak
    }
}

/// One line of the summary.
public struct RoutineFact: Hashable, Sendable, Identifiable {
    public var id: String
    public var symbol: String
    public var title: String
    public var value: String
    public var detail: String
    /// The studies behind a soft fact.
    public var source: String

    public init(id: String, symbol: String, title: String, value: String = "", detail: String = "", source: String = "") {
        self.id = id
        self.symbol = symbol
        self.title = title
        self.value = value
        self.detail = detail
        self.source = source
    }
}

public enum RoutineReport {
    /// Habits become automatic after about this many days on average (Lally 2010).
    public static let habitDays = 66

    public static func headline(_ run: RoutineRun, isPrayer: Bool = false, isIncantation: Bool = false) -> String {
        let total = max(1, run.steps.count)
        if isPrayer {
            return run.doneCount >= total ? tr("Prayer complete", "Gebet vollendet") : tr("Every moment counts", "Jeder Moment zählt")
        }
        if isIncantation {
            return run.doneCount >= total ? tr("Incantation complete", "Incantation abgeschlossen") : tr("Every moment counts", "Jeder Moment zählt")
        }
        if run.doneCount >= total { return tr("Morning routine complete", "Morgenroutine abgeschlossen") }
        if run.doneCount * 2 >= total { return tr("Good start", "Guter Start") }
        return tr("Every step counts", "Jeder Schritt zählt")
    }

    /// Pulse per step from readings in seconds since the routine started.
    public static func pulses(_ samples: [HeartRateSample], run: RoutineRun) -> [String: StepPulse] {
        var out: [String: StepPulse] = [:]
        for step in run.steps where step.seconds > 0 {
            let inside = samples.filter { $0.t >= step.start && $0.t <= step.start + step.seconds && $0.bpm >= 25 && $0.bpm <= 250 }
            guard !inside.isEmpty else { continue }
            let average = inside.map(\.bpm).reduce(0, +) / Double(inside.count)
            out[step.stepID] = StepPulse(average: Int(average.rounded()), peak: Int((inside.map(\.bpm).max() ?? average).rounded()))
        }
        return out
    }

    /// Duration, steps, streak, records, pulse. Plank and cold keep their records; the breath hold is a plain value –
    /// holding the breath longer is never a goal.
    public static func hardFacts(_ run: RoutineRun, streak: Int, previousBest: RoutineBests, heart: HeartRateSummary?) -> [RoutineFact] {
        var facts = [
            RoutineFact(id: "time", symbol: "clock", title: tr("Time", "Dauer"), value: TimeCode.clock(run.seconds)),
            RoutineFact(id: "steps", symbol: "checkmark.circle", title: tr("Steps", "Schritte"), value: "\(run.doneCount)/\(run.steps.count)"),
            RoutineFact(id: "streak", symbol: "flame", title: tr("Streak", "Serie"), value: days(streak)),
        ]
        if let cold = run.done(.cold) {
            facts.append(RoutineFact(id: "cold", symbol: "snowflake", title: tr("Cold", "Kälte"), value: TimeCode.clock(cold.seconds),
                                     detail: record(cold.seconds, previous: previousBest.cold)))
        }
        if let plank = run.done(.plank) {
            facts.append(RoutineFact(id: "plank", symbol: "figure.core.training", title: tr("Plank", "Plank"), value: TimeCode.clock(plank.seconds),
                                     detail: record(plank.seconds, previous: previousBest.plank)))
        }
        if let breathing = run.done(.wimHof) {
            facts.append(RoutineFact(id: "breaths", symbol: "wind", title: tr("Breaths", "Atemzüge"), value: "\(breathing.breaths)"))
            if let hold = breathing.holds.max(), hold > 0 {
                facts.append(RoutineFact(id: "hold", symbol: "timer", title: tr("Longest hold", "Längstes Halten"), value: TimeCode.clock(hold)))
            }
        }
        if let heart {
            facts.append(RoutineFact(id: "pulse", symbol: "heart.fill", title: tr("Heart rate", "Puls"),
                                     value: tr("avg \(heart.average) · max \(heart.high)", "Ø \(heart.average) · max. \(heart.high)")))
        }
        return facts
    }

    /// What probably happened in body and mind – research-based, with your numbers.
    public static func softFacts(_ run: RoutineRun, streak: Int, previousBest: RoutineBests, heart: HeartRateSummary?, pulses: [String: StepPulse] = [:]) -> [RoutineFact] {
        var facts: [RoutineFact] = []
        var seen = Set<RoutineEffect>()
        for step in run.steps where step.isDone && !seen.contains(step.effect) {
            seen.insert(step.effect)
            if let fact = soft(step, previousBest: previousBest, pulse: pulses[step.stepID]) { facts.append(fact) }
        }
        if let heart, heart.high > heart.start, heart.high > heart.end {
            facts.append(RoutineFact(
                id: "soft-heart", symbol: "heart.fill",
                title: tr("Pulse \(heart.start) → \(heart.high) → \(heart.end)", "Puls \(heart.start) → \(heart.high) → \(heart.end)"),
                detail: tr("Cold and holding drive your pulse up, breathing brings it back down: \(heart.high - heart.end) beats from the peak to the end. Studies use how fast the pulse falls after effort as a fitness marker – a single reading says little about it.",
                           "Kälte und Halten treiben den Puls hoch, die Atmung holt ihn zurück: \(heart.high - heart.end) Schläge von der Spitze bis zum Ende. Wie schnell der Puls nach Belastung sinkt, nutzen Studien als Fitnesszeichen – eine einzelne Messung sagt darüber wenig."),
                source: "Cole 1999 · NEJM"))
        }
        if streak > 0 {
            // No countdown: the research average is not a daily target.
            facts.append(RoutineFact(
                id: "soft-habit", symbol: "flame",
                title: streak == 1 ? tr("1 day in a row", "1 Tag in Folge") : tr("\(streak) days in a row", "\(streak) Tage in Folge"),
                detail: streak < habitDays
                    ? tr("Habits tend to get easier after about \(habitDays) days on average – with big differences between people. A missed day hardly changes that.",
                         "Gewohnheiten werden im Schnitt nach rund \(habitDays) Tagen leichter – mit großen Unterschieden zwischen Menschen. Ein ausgelassener Tag ändert daran kaum etwas.")
                    : tr("Habits tend to get easier after about \(habitDays) days on average – with big differences between people. For many people a habit then runs almost by itself.",
                         "Gewohnheiten werden im Schnitt nach rund \(habitDays) Tagen leichter – mit großen Unterschieden zwischen Menschen. Für viele läuft eine Gewohnheit dann fast von selbst."),
                source: "Lally 2010 · Eur J Soc Psychol"))
        }
        return facts
    }

    static func soft(_ step: RoutineStepResult, previousBest: RoutineBests, pulse: StepPulse?) -> RoutineFact? {
        let clock = TimeCode.clock(step.seconds)
        let pulseLine = pulse.map { tr(" Your pulse: up to \($0.peak).", " Dein Puls: bis \($0.peak).") } ?? ""
        switch step.effect {
        case .water:
            return RoutineFact(
                id: "soft-water", symbol: "drop.fill",
                title: tr("Topped up after the night", "Nach der Nacht aufgefüllt"),
                detail: tr("Overnight you lose water through breath and skin. Even 1–2 % too little measurably dulls attention, memory and mood – the glass after waking can even that out.",
                           "Über Nacht verlierst du Wasser über Atem und Haut. Schon 1–2 % zu wenig dämpfen Aufmerksamkeit, Gedächtnis und Stimmung messbar – das Glas nach dem Aufwachen kann das ausgleichen."),
                source: "Ganio 2011 · Armstrong 2012")
        case .cold:
            var detail = tr("Cold wakes your sympathetic nervous system: noradrenaline and dopamine can rise – many people feel more alert and clear afterwards. In a study with 3,018 people, finishing the shower with 30–90 s of cold led to 29 % fewer sick days.",
                            "Kälte weckt dein sympathisches Nervensystem: Noradrenalin und Dopamin können steigen – viele fühlen sich danach wacher und klarer. In einer Studie mit 3.018 Menschen führten 30–90 s kalt zum Schluss zu 29 % weniger Krankheitstagen.")
            if step.seconds >= 45 {
                let times = number(step.seconds / 30)
                detail += tr(" You stayed \(times)× as long as the shortest group.", " Du warst \(times)× so lange drunter wie die kürzeste Gruppe.")
            }
            return RoutineFact(id: "soft-cold", symbol: "snowflake", title: tr("\(clock) of cold", "\(clock) Kälte"),
                               detail: detail + pulseLine, source: "Buijze 2016 · Šrámek 2000")
        case .teeth:
            var detail = tr("Brushing regularly goes with a healthier heart: among 161,000 adults, brushing at least three times a day was linked to 10 % less atrial fibrillation and 12 % less heart failure over ten years.",
                            "Regelmäßiges Zähneputzen geht mit einem gesünderen Herzen einher: Bei 161.000 Erwachsenen hing mindestens dreimal täglich Putzen mit 10 % weniger Vorhofflimmern und 12 % weniger Herzschwäche über zehn Jahre zusammen.")
            if step.seconds >= 110 {
                detail += tr(" With \(clock) you made the recommended two minutes.", " Mit \(clock) hast du die empfohlenen zwei Minuten geschafft.")
            }
            return RoutineFact(id: "soft-teeth", symbol: "mouth.fill", title: tr("Fresh mouth", "Frischer Mund"),
                               detail: detail, source: "Chang 2020 · Eur J Prev Cardiol")
        case .plank:
            let target = step.target ?? 0
            let title: String
            if target > 0 {
                let percent = Int((step.seconds / target * 100).rounded())
                title = tr("Held \(clock) – \(percent) % of your goal", "\(clock) gehalten – \(percent) % deines Ziels")
            } else {
                title = tr("Held \(clock)", "\(clock) gehalten")
            }
            var detail = tr("Regular isometric training (holding under tension) lowered blood pressure most over weeks in a large meta-analysis: on average −8 / −4 mmHg. Your core keeps spine and posture stable.",
                            "Regelmäßiges isometrisches Training (Halten unter Spannung) senkte in einer großen Meta-Analyse den Blutdruck über Wochen am stärksten: im Schnitt −8 / −4 mmHg. Dein Rumpf stabilisiert dabei Wirbelsäule und Haltung.")
            if previousBest.plank > 0, step.seconds > previousBest.plank {
                let more = TimeCode.clock(step.seconds - previousBest.plank)
                detail += tr(" New record: +\(more)!", " Neuer Rekord: +\(more)!")
            }
            return RoutineFact(id: "soft-plank", symbol: "figure.core.training", title: title, detail: detail + pulseLine,
                               source: "Edwards 2023 · Br J Sports Med")
        case .wimHof:
            let title: String
            if let hold = step.holds.max(), hold > 0 {
                title = tr("\(step.breaths) breaths · longest hold \(TimeCode.clock(hold))", "\(step.breaths) Atemzüge · längstes Halten \(TimeCode.clock(hold))")
            } else {
                title = tr("\(step.breaths) deep breaths", "\(step.breaths) tiefe Atemzüge")
            }
            // No round-to-round gain and no record: a longer hold is never the goal.
            let detail = tr("Deep, fast breathing lowers CO₂, which makes holding easier afterwards. Hold only as long as it feels comfortable. Adrenaline rises for a while; in a study, trained people showed a far weaker inflammatory response.",
                            "Tiefes, schnelles Atmen senkt das CO₂ im Blut, dadurch fällt das Anhalten danach leichter. Halte nur so lange, wie es angenehm ist. Adrenalin steigt für kurze Zeit; in einer Studie zeigten Geübte eine deutlich schwächere Entzündungsreaktion.")
            return RoutineFact(id: "soft-breathing", symbol: "wind", title: title, detail: detail, source: "Kox 2014 · PNAS")
        case .prayer:
            return RoutineFact(
                id: "soft-prayer", symbol: "hands.sparkles",
                title: tr("\(TimeCode.minutes(step.seconds)) of prayer", "\(TimeCode.minutes(step.seconds)) Gebet"),
                detail: tr("Slow, rhythmic recitation brings breathing close to six breaths a minute – pulse and blood pressure swing in resonance and heart-rate variability rises (shown for the rosary and mantras).",
                           "Langsames, rhythmisches Rezitieren bringt den Atem nahe an sechs Züge pro Minute – Puls und Blutdruck schwingen in Resonanz, die Herzratenvariabilität steigt (gezeigt für Rosenkranz und Mantras)."),
                source: "Bernardi 2001 · BMJ")
        case .affirmation:
            return RoutineFact(
                id: "soft-affirmation", symbol: "megaphone.fill",
                title: tr("Into the day with intention", "Mit Absicht in den Tag"),
                detail: tr("Affirming your values activates the brain’s reward and self-related areas and, in studies, dampened the cortisol response to stress.",
                           "Sich die eigenen Werte zu bestätigen aktiviert Belohnungs- und Selbst-Areale im Gehirn und dämpfte in Studien die Cortisol-Antwort auf Stress."),
                source: "Cascio 2016 · Creswell 2005")
        case .other:
            return nil
        }
    }

    static func record(_ seconds: TimeInterval, previous: TimeInterval) -> String {
        guard seconds > 0 else { return "" }
        if previous <= 0 { return tr("First time", "Erstes Mal") }
        if seconds > previous { return tr("New record!", "Neuer Rekord!") }
        return tr("Best \(TimeCode.clock(previous))", "Rekord \(TimeCode.clock(previous))")
    }

    static func days(_ n: Int) -> String {
        n == 1 ? tr("1 day", "1 Tag") : tr("\(n) days", "\(n) Tage")
    }

    /// "4" or "2.5" ("2,5" in German).
    static func number(_ x: Double) -> String {
        let rounded = (x * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 0.05 { return "\(Int(rounded.rounded()))" }
        let text = String(format: "%.1f", rounded)
        return AppLanguage.current == .de ? text.replacingOccurrences(of: ".", with: ",") : text
    }
}
