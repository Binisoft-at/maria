import Foundation

// What happens while a routine step runs – the same on iPhone and Apple Watch: spoken time, haptics,
// Wim Hof rounds and the plank's colour stages. Pure functions of the elapsed time, so they can be tested.

/// The words Maria says during a routine.
public enum RoutineSpeech {
    /// "30 seconds", "1 minute", "1 minute 30", "2 minutes" (German: "30 Sekunden", "1 Minute", "1 Minute 30", "2 Minuten").
    public static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s < 60 { return tr("\(s) seconds", "\(s) Sekunden") }
        let m = s / 60
        let rest = s % 60
        let minutes = m == 1 ? tr("1 minute", "1 Minute") : tr("\(m) minutes", "\(m) Minuten")
        if rest == 0 { return minutes }
        return m == 1 ? tr("1 minute \(rest)", "1 Minute \(rest)") : tr("\(m) minutes \(rest)", "\(m) Minuten \(rest)")
    }

    /// "30 seconds left" / "Noch 30 Sekunden".
    public static func remaining(_ seconds: Int) -> String {
        tr("\(duration(seconds)) left", "Noch \(duration(seconds))")
    }

    public static var halfway: String { tr("Halfway", "Halbzeit") }
    public static var done: String { tr("Done!", "Geschafft!") }
    public static var goal: String { tr("Goal reached! Keep going if you can.", "Ziel erreicht! Weiter, wenn du kannst.") }
    public static var start: String { tr("Good morning. Let’s go.", "Guten Morgen. Los geht’s.") }
    public static var finished: String { tr("Routine complete. A strong start to the day!", "Routine geschafft. Starker Start in den Tag!") }
    public static var prayerFinished: String { tr("Prayer complete.", "Gebet vollendet.") }
    public static var incantationFinished: String { tr("Incantation complete.", "Incantation abgeschlossen.") }

    /// The first line: "Good morning" for the morning routine – a prayer or an incantation (maybe in the evening)
    /// starts with its own name.
    public static func opening(_ routine: Routine) -> String? { routine.isPrayer || routine.isIncantation ? nil : start }

    /// The last line.
    public static func closing(_ routine: Routine) -> String {
        if routine.isPrayer { return prayerFinished }
        return routine.isIncantation ? incantationFinished : finished
    }

    /// Lines for the time past the target – one after another, every 30 seconds.
    public static var motivation: [String] {
        [tr("strong!", "stark!"), tr("you’re on fire!", "du brennst!"), tr("keep going!", "weiter so!"),
         tr("incredible!", "unglaublich!"), tr("hold on!", "halte durch!"), tr("legendary!", "legendär!"),
         tr("unstoppable!", "unaufhaltsam!"), tr("pure fire!", "pures Feuer!")]
    }

    /// A line as Maria speaks it (motivational voice unless the step asks for another).
    public static func item(_ text: String, style: VoiceStyle = .motivational) -> SpeechItem {
        SpeechItem(id: "routine-\(style.rawValue)-\(text)", text: text, style: style)
    }
}

/// Something that happens at a moment of a step.
public struct RoutineCue: Equatable, Sendable {
    public enum Haptic: String, Sendable {
        case tick, inhale, exhale, hold, milestone, success, fire
    }

    /// Seconds since the step (or the block of a breathing step) started.
    public var at: TimeInterval
    /// Spoken, if anything.
    public var text: String?
    public var haptic: Haptic
    /// The timer reached its target and ends itself.
    public var finishes: Bool

    public init(at: TimeInterval, text: String?, haptic: Haptic, finishes: Bool = false) {
        self.at = at
        self.text = text
        self.haptic = haptic
        self.finishes = finishes
    }
}

public enum RoutineCues {
    /// A timer (e.g. cold shower): the time every `every` seconds, "halfway", "30 seconds left", ticks in the last
    /// three seconds and "Done!" at the target. Without `autoFinish` it counts on, saying the time, until `limit`.
    public static func timer(target: Int, every: Int, autoFinish: Bool, limit: Int? = nil) -> [RoutineCue] {
        var cues = countdown(target: target, every: every)
        cues.append(RoutineCue(at: TimeInterval(target), text: RoutineSpeech.done, haptic: .success, finishes: autoFinish))
        if !autoFinish, every > 0 {
            let end = limit ?? target + 600
            for t in stride(from: target + every, through: end, by: every) {
                cues.append(RoutineCue(at: TimeInterval(t), text: RoutineSpeech.duration(t), haptic: .milestone))
            }
        }
        return cues
    }

    /// A challenge (plank): like a timer up to the target, then on into overtime with fire and motivation.
    public static func challenge(target: Int, every: Int, limit: Int? = nil) -> [RoutineCue] {
        var cues = countdown(target: target, every: every)
        cues.append(RoutineCue(at: TimeInterval(target), text: RoutineSpeech.goal, haptic: .success))
        let step = every > 0 ? every : 30
        let end = limit ?? target + 1800
        let lines = RoutineSpeech.motivation
        var i = 0
        for t in stride(from: target + step, through: end, by: step) {
            let text = every > 0 ? "\(RoutineSpeech.duration(t)) – \(lines[i % lines.count])" : nil
            cues.append(RoutineCue(at: TimeInterval(t), text: text, haptic: .fire))
            i += 1
        }
        return cues
    }

    /// The cues for a timer or challenge step.
    public static func cues(for step: RoutineStep, target: Int? = nil) -> [RoutineCue] {
        let goal = max(1, target ?? step.seconds)
        switch step.kind {
        case .challenge: return challenge(target: goal, every: step.cueEvery)
        default: return timer(target: goal, every: step.cueEvery, autoFinish: step.autoFinish)
        }
    }

    /// Everything before the target.
    private static func countdown(target: Int, every: Int) -> [RoutineCue] {
        var cues: [RoutineCue] = []
        if every > 0 {
            var t = every
            while t < target {
                let left = target - t
                if left >= 10 {
                    let text: String
                    if left == 30 {
                        text = RoutineSpeech.remaining(30)
                    } else if t * 2 == target && target >= 120 {
                        text = RoutineSpeech.halfway
                    } else {
                        text = RoutineSpeech.duration(t)
                    }
                    cues.append(RoutineCue(at: TimeInterval(t), text: text, haptic: .milestone))
                }
                t += every
            }
            // "30 seconds left" even when it falls between two announcements.
            if target > 45, (target - 30) % every != 0 {
                cues.append(RoutineCue(at: TimeInterval(target - 30), text: RoutineSpeech.remaining(30), haptic: .milestone))
            }
        }
        if target > 5 {
            for t in (target - 3)..<target {
                cues.append(RoutineCue(at: TimeInterval(t), text: nil, haptic: .tick))
            }
        }
        return cues.sorted { $0.at < $1.at }
    }
}

// MARK: - Wim Hof

/// A part of a Wim Hof breathing step.
public enum WimHofBlock: Hashable, Sendable {
    /// A short lead-in, then `breaths` deep breaths.
    case breaths(round: Int)
    /// Breathe out and hold – until you tap.
    case retention(round: Int)
    /// Breathe in fully and hold for `recoveryHold`, then let go.
    case recovery(round: Int)
    /// Without holding: a short rest of normal breathing between rounds.
    case rest(round: Int)

    public var round: Int {
        switch self {
        case .breaths(let r), .retention(let r), .recovery(let r), .rest(let r): return r
        }
    }
}

/// Where you are inside a round of breaths.
public struct WimHofBreath: Equatable, Sendable {
    /// 1-based.
    public var number: Int
    public var phase: BreathPhase
    /// 0 … 1 inside the phase.
    public var progress: Double

    /// For an orb: small after breathing out, large after breathing in.
    public var scale: Double {
        switch phase {
        case .inhale, .topUp, .holdIn: return 0.55 + 0.45 * (phase == .inhale ? progress : 1)
        case .exhale, .holdOut: return 1 - 0.45 * (phase == .exhale ? progress : 1)
        }
    }
}

public struct WimHofPlan: Sendable {
    public let options: WimHofOptions
    public let blocks: [WimHofBlock]

    /// Seconds before the first breath of a round ("Round one").
    public static let leadIn: TimeInterval = 3
    /// Breathing in takes a little longer than letting go.
    public static let inhaleShare = 0.55
    public static let restSeconds: TimeInterval = 15
    /// Breathing in before the recovery hold, and letting go after it.
    public static let recoveryBreath: TimeInterval = 2.5
    /// Assumed hold for time estimates.
    static let typicalHold: TimeInterval = 75

    public init(_ options: WimHofOptions) {
        self.options = options
        let rounds = max(1, options.rounds)
        var blocks: [WimHofBlock] = []
        for r in 1...rounds {
            blocks.append(.breaths(round: r))
            if options.retention {
                blocks.append(.retention(round: r))
                blocks.append(.recovery(round: r))
            } else if r < rounds {
                blocks.append(.rest(round: r))
            }
        }
        self.blocks = blocks
    }

    var pace: TimeInterval { max(1, options.secondsPerBreath) }
    var breathCount: Int { max(1, options.breaths) }

    /// nil = until you tap (the hold).
    public func duration(of block: WimHofBlock) -> TimeInterval? {
        switch block {
        case .breaths: return Self.leadIn + Double(breathCount) * pace
        case .retention: return nil
        case .recovery: return Self.recoveryBreath * 2 + max(0, options.recoveryHold)
        case .rest: return Self.restSeconds
        }
    }

    public var estimatedSeconds: Double {
        blocks.reduce(0) { $0 + (duration(of: $1) ?? Self.typicalHold) }
    }

    /// The breath at `elapsed` seconds into a block of breaths; nil during the lead-in and after the last breath.
    public func breath(at elapsed: TimeInterval) -> WimHofBreath? {
        let t = elapsed - Self.leadIn
        guard t >= 0 else { return nil }
        let index = Int(t / pace)
        guard index < breathCount else { return nil }
        let within = t - Double(index) * pace
        let inhale = pace * Self.inhaleShare
        if within < inhale {
            return WimHofBreath(number: index + 1, phase: .inhale, progress: within / inhale)
        }
        return WimHofBreath(number: index + 1, phase: .exhale, progress: (within - inhale) / (pace - inhale))
    }

    /// Spoken cues and haptics inside a block, relative to its start.
    public func cues(for block: WimHofBlock) -> [RoutineCue] {
        switch block {
        case .breaths(let round):
            var cues = [RoutineCue(at: 0, text: tr("Round \(round)", "Runde \(round)"), haptic: .milestone)]
            let inhale = pace * Self.inhaleShare
            for n in 1...breathCount {
                let start = Self.leadIn + Double(n - 1) * pace
                cues.append(RoutineCue(at: start, text: inhaleCue(n), haptic: .inhale))
                cues.append(RoutineCue(at: start + inhale, text: exhaleCue(n), haptic: .exhale))
            }
            return cues
        case .retention:
            return stride(from: 30, through: 600, by: 30).map {
                RoutineCue(at: TimeInterval($0), text: RoutineSpeech.duration($0), haptic: .milestone)
            }
        case .recovery:
            let hold = max(0, options.recoveryHold)
            return [
                RoutineCue(at: 0, text: tr("Breathe in deeply – and hold", "Tief einatmen – und halten"), haptic: .inhale),
                RoutineCue(at: Self.recoveryBreath + hold, text: BreathPhase.holdOut.spokenCue, haptic: .exhale),
            ]
        case .rest:
            return [RoutineCue(at: 0, text: tr("Breathe normally", "Ganz normal atmen"), haptic: .hold)]
        }
    }

    /// Short words at a fast pace, the full cue when there is time for it.
    private var shortWords: Bool { pace * Self.inhaleShare < 1.5 }

    func inhaleCue(_ n: Int) -> String {
        if n == breathCount && n > 1 { return tr("Last one", "Letzter") }
        if n % 10 == 0 { return String(n) }
        return shortWords ? tr("In", "Rein") : BreathPhase.inhale.spokenCue
    }

    func exhaleCue(_ n: Int) -> String {
        if n == breathCount && options.retention { return tr("Breathe out – and hold", "Ausatmen – und halten") }
        return shortWords ? tr("Out", "Raus") : BreathPhase.exhale.spokenCue
    }

    /// Every line a breathing step can say (to prepare voice clips).
    public var phrases: [String] {
        var out: [String] = []
        for block in blocks {
            for cue in cues(for: block) {
                if let text = cue.text, !out.contains(text) { out.append(text) }
            }
        }
        return out
    }
}

// MARK: - Challenge look

/// A colour as hue, saturation and brightness (0 … 1).
public struct RoutineHSB: Equatable, Sendable {
    public var hue: Double
    public var saturation: Double
    public var brightness: Double

    public init(_ hue: Double, _ saturation: Double, _ brightness: Double) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
    }
}

/// How a challenge (plank) looks at a moment: grey and simple at the start, full colour and fire past the target.
/// Small changes every 10 seconds, bigger ones every 30 seconds, a whole new look every fifth of the target
/// (every minute for 5 minutes).
public struct ChallengeStage: Equatable, Sendable {
    /// Completed 10-second steps.
    public var tens: Int
    /// Completed 30-second steps.
    public var halves: Int
    /// The look: 0 … 4 up to the target, 5 = past it.
    public var stage: Int
    /// 0 at the start, 1 at the target, up to 2 far past it – changes every 10 seconds.
    public var heat: Double
    public var isOvertime: Bool
    /// 0 … 1: the fire grows over the first three minutes past the target.
    public var fire: Double
    public var primary: RoutineHSB
    public var secondary: RoutineHSB
    public var headline: String

    /// One look per fifth of the target: grey-blue, blue, teal, gold, orange – then fire red.
    static let palette: [(RoutineHSB, RoutineHSB)] = [
        (RoutineHSB(0.60, 0.06, 0.42), RoutineHSB(0.60, 0.04, 0.22)),
        (RoutineHSB(0.58, 0.40, 0.55), RoutineHSB(0.64, 0.45, 0.28)),
        (RoutineHSB(0.45, 0.55, 0.58), RoutineHSB(0.52, 0.60, 0.30)),
        (RoutineHSB(0.13, 0.70, 0.80), RoutineHSB(0.08, 0.65, 0.40)),
        (RoutineHSB(0.07, 0.85, 0.90), RoutineHSB(0.98, 0.70, 0.45)),
        (RoutineHSB(0.02, 0.95, 1.00), RoutineHSB(0.95, 0.90, 0.50)),
    ]

    public static func at(_ elapsed: TimeInterval, target: TimeInterval) -> ChallengeStage {
        let t = max(0, elapsed)
        let goal = max(10, target)
        let tens = Int(t / 10)
        let halves = Int(t / 30)
        let isOvertime = t >= goal
        let stage = isOvertime ? 5 : min(4, Int(t / (goal / 5)))
        let heat = min(2, Double(tens * 10) / goal)
        let fire = isOvertime ? min(1, Double(Int((t - goal) / 10) * 10 + 10) / 180) : 0
        var (primary, secondary) = palette[stage]
        // Inside a look: a bit more colour every 30 seconds, a touch brighter every 10 seconds.
        let halvesInStage = stage < 5 ? halves - Int(Double(stage) * goal / 5 / 30) : min(6, halves - Int(goal / 30))
        let tensInHalf = tens % 3
        primary.saturation = min(1, primary.saturation + 0.05 * Double(max(0, halvesInStage)))
        secondary.saturation = min(1, secondary.saturation + 0.05 * Double(max(0, halvesInStage)))
        primary.brightness = min(1, primary.brightness + 0.025 * Double(tensInHalf))
        return ChallengeStage(tens: tens, halves: halves, stage: stage, heat: heat, isOvertime: isOvertime, fire: fire,
                              primary: primary, secondary: secondary, headline: headline(t, goal: goal))
    }

    static func headline(_ t: TimeInterval, goal: TimeInterval) -> String {
        if t >= goal {
            let over = t - goal
            if over >= 120 { return tr("Legendary", "Legendär") }
            if over >= 60 { return tr("Unstoppable", "Unaufhaltsam") }
            return tr("On fire!", "Feuer!")
        }
        switch t / goal {
        case ..<0.2: return tr("Settle in", "Ruhig rein")
        case ..<0.4: return tr("Steady", "Stabil")
        case ..<0.6: return tr("Strong", "Stark")
        case ..<0.8: return tr("Powerful", "Kraftvoll")
        default: return tr("Almost there!", "Fast da!")
        }
    }
}

// MARK: - Clock

/// Elapsed time with pauses, from dates you pass in (testable, survives the watch going to sleep).
public struct RoutineClock: Equatable, Sendable {
    private var runningSince: Date?
    private var banked: TimeInterval = 0

    public init() {}

    public var isRunning: Bool { runningSince != nil }

    public mutating func start(_ now: Date = Date()) {
        guard runningSince == nil else { return }
        runningSince = now
    }

    public mutating func pause(_ now: Date = Date()) {
        guard let since = runningSince else { return }
        banked += max(0, now.timeIntervalSince(since))
        runningSince = nil
    }

    public func elapsed(_ now: Date = Date()) -> TimeInterval {
        banked + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
}

// MARK: - Phrases

/// Every line a routine can say – the iPhone prepares them as voice clips and sends them to the watch.
public enum RoutinePhrases {
    /// Every line a routine can say, in the order it says them – so the voice made before the start (and in the
    /// background) is ready for the first lines first. Each line once.
    public static func items(for routine: Routine) -> [SpeechItem] {
        var items: [SpeechItem] = []
        if let opening = RoutineSpeech.opening(routine) { items.append(RoutineSpeech.item(opening)) }
        for step in routine.activeSteps {
            items.append(RoutineSpeech.item(step.displayTitle))
            switch step.kind {
            case .timer:
                let targets = Set([step.seconds] + step.quickSeconds)
                for target in targets.sorted() {
                    let cues = RoutineCues.timer(target: target, every: step.cueEvery, autoFinish: step.autoFinish, limit: target + 300)
                    items += cues.compactMap(\.text).map { RoutineSpeech.item($0) }
                }
                // The time left and the counted last seconds (iPhone and Mac).
                items += RoutineCountdown.phrases(for: step).map { RoutineSpeech.item($0) }
                // The watch's countdown (its own marks, the same words) – said in the same voice there.
                items += GoalCountdown.phrases(targets: targets.sorted(), every: step.cueEvery).map { RoutineSpeech.item($0) }
            case .challenge:
                items += RoutineCues.challenge(target: step.seconds, every: step.cueEvery, limit: step.seconds + 600)
                    .compactMap(\.text).map { RoutineSpeech.item($0) }
                items += RoutineCountdown.phrases(for: step).map { RoutineSpeech.item($0) }
                items += GoalCountdown.phrases(targets: [step.seconds], every: step.cueEvery).map { RoutineSpeech.item($0) }
            case .breathing:
                items += WimHofPlan(step.breathing).phrases.map { RoutineSpeech.item($0) }
            case .prayer:
                // Read aloud slowly; parts you know by heart are not spoken.
                items += step.prayer.parts.filter { $0.spoken && !$0.text.isEmpty }.map { prayerItem($0) }
            case .audio:
                items += step.affirmations.lines.map { RoutineSpeech.item($0) }
            case .check:
                break
            }
        }
        // "Done!" also ends breathing and prayer – always in the iPhone's voice.
        items.append(RoutineSpeech.item(RoutineSpeech.done))
        items.append(RoutineSpeech.item(RoutineSpeech.closing(routine)))
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    /// A prayer part as Maria reads it.
    public static func prayerItem(_ part: PrayerPart) -> SpeechItem {
        SpeechItem(id: "prayer-\(part.id)", text: part.spokenText, style: .prayerful)
    }
}
