import Foundation

// MARK: - Answers

/// What's going on in the head right now. Several can be true at once.
public enum MindState: String, Codable, CaseIterable, Sendable, Identifiable {
    case racing, worried, scattered, foggy, heavy, selfCritical = "self_critical", irritated, clear

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .racing: return "Racing"
        case .worried: return "Worried"
        case .scattered: return "Scattered"
        case .foggy: return "Foggy"
        case .heavy: return "Heavy"
        case .selfCritical: return "Hard on myself"
        case .irritated: return "Irritated"
        case .clear: return "Clear"
        }
    }

    public var symbol: String {
        switch self {
        case .racing: return "tornado"
        case .worried: return "cloud.drizzle"
        case .scattered: return "circle.grid.cross"
        case .foggy: return "cloud.fog"
        case .heavy: return "cloud.heavyrain"
        case .selfCritical: return "exclamationmark.bubble"
        case .irritated: return "flame"
        case .clear: return "sun.max"
        }
    }
}

/// What the body reports right now. Several can be true at once.
public enum BodyState: String, Codable, CaseIterable, Sendable, Identifiable {
    case tense, restless, shallowBreath = "shallow_breath", tired, craving, relaxed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tense: return "Tense"
        case .restless: return "Restless"
        case .shallowBreath: return "Tight chest"
        case .tired: return "Tired"
        case .craving: return "Craving"
        case .relaxed: return "At ease"
        }
    }

    public var symbol: String {
        switch self {
        case .tense: return "bolt"
        case .restless: return "figure.walk.motion"
        case .shallowBreath: return "lungs"
        case .tired: return "battery.25percent"
        case .craving: return "smoke"
        case .relaxed: return "leaf"
        }
    }
}

/// What would help most right now.
public enum CheckInNeed: String, Codable, CaseIterable, Sendable, Identifiable {
    case calm, focus, energy, rest, sleep, kindness, perform, presence

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calm: return "Calm down"
        case .focus: return "Focus"
        case .energy: return "Energy"
        case .rest: return "Recharge"
        case .sleep: return "Sleep"
        case .kindness: return "Feel better"
        case .perform: return "Get ready"
        case .presence: return "Just be here"
        }
    }

    public var detail: String {
        switch self {
        case .calm: return "Slow the system down"
        case .focus: return "Gather a scattered mind"
        case .energy: return "Wake up without coffee"
        case .rest: return "Deep rest, then go on"
        case .sleep: return "Wind down for the night"
        case .kindness: return "Lift the mood, be kind"
        case .perform: return "Before a big moment"
        case .presence: return "Sit, nothing to fix"
        }
    }

    public var symbol: String {
        switch self {
        case .calm: return "water.waves"
        case .focus: return "scope"
        case .energy: return "sun.max"
        case .rest: return "battery.100percent.bolt"
        case .sleep: return "moon.stars"
        case .kindness: return "heart"
        case .perform: return "flag.checkered"
        case .presence: return "circle.dotted"
        }
    }
}

public struct CheckInAnswers: Codable, Equatable, Sendable {
    /// 1 = drained … 5 = wired.
    public var energy: Int
    /// 1 = awful … 5 = great.
    public var pleasantness: Int
    public var mind: Set<MindState>
    public var body: Set<BodyState>
    public var need: CheckInNeed
    /// Time available right now.
    public var minutes: Int

    public init(energy: Int = 3, pleasantness: Int = 3, mind: Set<MindState> = [], body: Set<BodyState> = [], need: CheckInNeed = .calm, minutes: Int = 10) {
        self.energy = energy
        self.pleasantness = pleasantness
        self.mind = mind
        self.body = body
        self.need = need
        self.minutes = minutes
    }

    public static let timeChoices = [2, 5, 10, 20]

    /// The 1–5 mood the session journal uses.
    public var mood: Mood { Mood(rawValue: min(5, max(1, pleasantness))) ?? .okay }
}

// MARK: - State

/// Where the answers land on the energy × pleasantness map (Russell's circumplex / the Mood Meter).
public enum CheckInQuadrant: String, Codable, Sendable {
    case stressed, energized, drained, calm, steady

    public var title: String {
        switch self {
        case .stressed: return "Wound up"
        case .energized: return "Charged"
        case .drained: return "Running low"
        case .calm: return "Settled"
        case .steady: return "In between"
        }
    }

    public var palette: Palette {
        switch self {
        case .stressed: return .ember
        case .energized: return .dawn
        case .drained: return .lavender
        case .calm: return .sage
        case .steady: return .mist
        }
    }

    public var symbol: String {
        switch self {
        case .stressed: return "bolt.heart"
        case .energized: return "sun.max"
        case .drained: return "battery.25percent"
        case .calm: return "leaf"
        case .steady: return "circle.lefthalf.filled"
        }
    }
}

public struct CheckInPick: Codable, Equatable, Sendable, Identifiable {
    public var practiceID: String
    public var minutes: Int
    /// Why this fits the answers, in one or two sentences.
    public var reason: String
    /// Short research pointer, e.g. "Balban et al., 2023".
    public var evidence: String

    public var id: String { practiceID }
}

public struct CheckInResult: Codable, Equatable, Sendable {
    public var quadrant: CheckInQuadrant
    /// e.g. "Wound up · racing mind, tense body"
    public var summary: String
    /// One line that names what the answers suggest.
    public var insight: String
    public var primary: CheckInPick?
    public var alternatives: [CheckInPick]
}

/// The last check-in, kept on the device.
public struct CheckInRecord: Codable, Equatable, Sendable {
    public var date: Date
    public var answers: CheckInAnswers
    public var result: CheckInResult

    public init(date: Date, answers: CheckInAnswers, result: CheckInResult) {
        self.date = date
        self.answers = answers
        self.result = result
    }
}

// MARK: - Engine

/// Turns a short check-in into a practice recommendation with a duration.
///
/// The answers are mapped to signals (quadrant strength, selected mind and body states, the need, the time
/// of day). Every candidate practice weighs those signals; the best fitting candidates that exist in the
/// library and fit the available time win. Pure and deterministic, so it is unit tested on Linux.
public enum CheckIn {
    enum Signal: Hashable {
        case stressed, energized, drained, calm, unpleasant, pleasant, wired, tired
        case mind(MindState)
        case body(BodyState)
        case need(CheckInNeed)
        case morning, midday, evening, night
    }

    enum Family { case breath, body, mind, heart, move, visualize }

    struct Candidate {
        let id: String
        let family: Family
        let weights: [Signal: Double]
        let reason: String
        let evidence: String
    }

    /// Practice ids → duration in seconds, from the library the user actually has.
    public static func recommend(_ answers: CheckInAnswers, catalog: [String: TimeInterval], moment: DayMoment = DayMoment()) -> CheckInResult {
        let signals = signals(for: answers, moment: moment)
        let available = Double(max(1, answers.minutes))

        var scored: [(candidate: Candidate, minutes: Double, score: Double)] = []
        for candidate in candidates {
            guard let seconds = catalog[candidate.id], seconds > 0 else { continue }
            let minutes = seconds / 60
            var score = 0.0
            for (signal, weight) in candidate.weights {
                score += weight * (signals[signal] ?? 0)
            }
            // Time: prefer practices that use most of the time there is.
            if minutes <= limit(available) {
                score += 1.2 * min(1, minutes / available)
            } else {
                score -= 4 + (minutes - available) * 0.2
            }
            scored.append((candidate, minutes, score))
        }
        // Never recommend much more than the time there is – unless the library has nothing that short.
        let fitting = scored.filter { $0.minutes <= limit(available) }
        if fitting.count >= 3 { scored = fitting }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.candidate.id < $1.candidate.id }

        // Primary = best; alternatives prefer a different approach (breath vs. body vs. mind …).
        var picks: [(Candidate, Double)] = []
        if let first = scored.first { picks.append((first.candidate, first.minutes)) }
        // A different approach only if it is nearly as fitting as the runner-up.
        let runnerUp = scored.dropFirst().first?.score ?? 0
        if let different = scored.dropFirst().first(where: { $0.candidate.family != picks.first?.0.family }),
           different.score >= runnerUp - 1 {
            picks.append((different.candidate, different.minutes))
        }
        for entry in scored.dropFirst() where picks.count < 3 && !picks.contains(where: { $0.0.id == entry.candidate.id }) {
            picks.append((entry.candidate, entry.minutes))
        }

        let quadrant = quadrant(for: answers)
        let made = picks.map { candidate, minutes in
            CheckInPick(practiceID: candidate.id, minutes: max(1, Int(minutes.rounded())), reason: candidate.reason, evidence: candidate.evidence)
        }
        return CheckInResult(
            quadrant: quadrant,
            summary: summary(for: answers, quadrant: quadrant),
            insight: insight(for: answers, quadrant: quadrant),
            primary: made.first,
            alternatives: Array(made.dropFirst())
        )
    }

    /// The longest practice that still fits: a little slack, because "5 minutes" is rarely exact.
    static func limit(_ available: Double) -> Double { available * 1.3 + 1 }

    public static func quadrant(for answers: CheckInAnswers) -> CheckInQuadrant {
        let a = answers.energy - 3
        let v = answers.pleasantness - 3
        if a > 0 && v <= 0 { return .stressed }
        if a > 0 && v > 0 { return .energized }
        if a < 0 && v <= 0 { return .drained }
        if a < 0 && v > 0 { return .calm }
        if v > 0 { return .calm }
        if v < 0 { return answers.mind.contains(.racing) || answers.mind.contains(.worried) ? .stressed : .drained }
        return .steady
    }

    static func signals(for answers: CheckInAnswers, moment: DayMoment) -> [Signal: Double] {
        let a = Double(min(5, max(1, answers.energy)) - 3) / 2
        let v = Double(min(5, max(1, answers.pleasantness)) - 3) / 2
        let hi = max(0, a), lo = max(0, -a), pos = max(0, v), neg = max(0, -v)
        let neutral = 1 - abs(v)
        var s: [Signal: Double] = [
            .stressed: hi * (neg + 0.4 * neutral),
            .energized: hi * pos,
            .drained: lo * (neg + 0.4 * neutral),
            .calm: lo * pos + (1 - abs(a)) * pos * 0.5,
            .unpleasant: neg,
            .pleasant: pos,
            .wired: hi,
            .tired: lo,
        ]
        for m in answers.mind { s[.mind(m)] = 1 }
        for b in answers.body { s[.body(b)] = 1 }
        s[.need(answers.need)] = 1.5
        switch moment {
        case .earlyMorning, .morning: s[.morning] = 1
        case .midday, .afternoon: s[.midday] = 1
        case .evening: s[.evening] = 1
        case .night: s[.night] = 1
        }
        return s
    }

    static func summary(for answers: CheckInAnswers, quadrant: CheckInQuadrant) -> String {
        var parts: [String] = []
        let mind = MindState.allCases.filter { answers.mind.contains($0) && $0 != .clear }
        if !mind.isEmpty {
            parts.append(mind.prefix(2).map { $0 == .selfCritical ? "self-critical" : $0.title.lowercased() }.joined(separator: " & ") + " mind")
        } else if answers.mind.contains(.clear) {
            parts.append("clear mind")
        }
        let body = BodyState.allCases.filter { answers.body.contains($0) && $0 != .relaxed }
        if !body.isEmpty {
            parts.append(body.prefix(2).map { state -> String in
                switch state {
                case .tense: return "tense body"
                case .restless: return "restless body"
                case .shallowBreath: return "tight chest"
                case .tired: return "tired body"
                case .craving: return "craving"
                case .relaxed: return "body at ease"
                }
            }.joined(separator: " & "))
        } else if answers.body.contains(.relaxed) {
            parts.append("body at ease")
        }
        return ([quadrant.title] + parts).joined(separator: " · ")
    }

    static func insight(for answers: CheckInAnswers, quadrant: CheckInQuadrant) -> String {
        if answers.body.contains(.craving) {
            return "Urges rise, peak and pass – usually within minutes. You don't have to act on this one."
        }
        if answers.mind.contains(.selfCritical) {
            return "The inner critic is loud. Kindness works better than pushing harder – it is also what helps you try again."
        }
        switch quadrant {
        case .stressed:
            if answers.need == .perform { return "Some activation helps you perform. The aim is steady, not flat." }
            return "Your system is revved up. Calm the body first – the mind follows the breath."
        case .energized:
            return "Good energy. Point it somewhere: one clear intention beats a busy mind."
        case .drained:
            if answers.need == .energy { return "Low battery. Movement and brisk breath wake you more reliably than willpower." }
            return "You're running low. Deep rest restores more than pushing through."
        case .calm:
            return "A settled moment – a good time to practise attention itself."
        case .steady:
            return "Somewhere in the middle. A short practice tips the day in a good direction."
        }
    }

    // MARK: Candidates

    static let candidates: [Candidate] = [
        // Breath
        Candidate(id: "physiological-sigh", family: .breath,
                  weights: [.stressed: 2, .wired: 0.5, .body(.shallowBreath): 1.5, .mind(.racing): 0.5, .need(.calm): 1.2, .need(.perform): 0.5],
                  reason: "Two inhales through the nose, one long exhale through the mouth. A fast way to downshift in real time, right where you are.",
                  evidence: "Balban et al., 2023"),
        Candidate(id: "cyclic-sighing", family: .breath,
                  weights: [.stressed: 2, .unpleasant: 1, .body(.shallowBreath): 1.5, .mind(.worried): 1, .mind(.racing): 0.5, .need(.calm): 1.6, .need(.kindness): 0.5, .body(.craving): 0.5, .need(.rest): 0.6, .need(.sleep): 0.5],
                  reason: "Five minutes of long, slow exhales. In a Stanford study this improved mood and calmed breathing more than mindfulness meditation did.",
                  evidence: "Balban et al., 2023"),
        Candidate(id: "box-breathing", family: .breath,
                  weights: [.stressed: 1, .need(.calm): 0.8, .need(.perform): 1.4, .need(.focus): 0.8, .mind(.scattered): 0.5, .mind(.irritated): 0.5],
                  reason: "Four equal sides – in, hold, out, hold. It steadies the nerves while keeping you alert, which is why athletes and first responders use it under pressure.",
                  evidence: "Paced-breathing research; Röttger et al., 2021"),
        Candidate(id: "relax-478", family: .breath,
                  weights: [.need(.sleep): 2, .night: 1, .evening: 0.5, .stressed: 0.8, .mind(.racing): 0.5, .morning: -0.5],
                  reason: "The long hold and longer exhale slow the heart and tell the body it is safe to let go – a classic for falling asleep.",
                  evidence: "Slow-breathing research; Zaccaro et al., 2018"),
        Candidate(id: "coherent-breathing", family: .breath,
                  weights: [.stressed: 1, .mind(.worried): 1, .need(.calm): 1.3, .body(.restless): 0.5, .need(.focus): 0.4, .unpleasant: 0.3],
                  reason: "About six breaths a minute – the pace where heart rate and breath fall into rhythm and heart-rate variability rises.",
                  evidence: "Lehrer & Gevirtz, 2014"),
        Candidate(id: "kapalabhati", family: .breath,
                  weights: [.need(.energy): 2.5, .mind(.foggy): 1.5, .tired: 0.5, .morning: 0.4, .night: -3, .evening: -1.5, .stressed: -2, .body(.shallowBreath): -1, .mind(.worried): -1,
                            .need(.rest): -2, .need(.sleep): -3, .need(.calm): -2, .need(.kindness): -1, .need(.presence): -1],
                  reason: "Short, sharp exhales through the nose wake the body up within minutes – energy without coffee. Skip it if you're pregnant, have high blood pressure or feel dizzy.",
                  evidence: "Traditional yoga practice"),

        // Body
        Candidate(id: "nsdr-10", family: .body,
                  weights: [.tired: 1.5, .drained: 1.5, .need(.rest): 2.5, .midday: 1, .mind(.foggy): 1, .body(.tired): 1.2, .need(.energy): 0.5, .night: -0.8],
                  reason: "Ten minutes of guided deep rest lying down. You come back clearer than after scrolling – a nap without the grogginess.",
                  evidence: "Yoga nidra / NSDR; Kjaer et al., 2002"),
        Candidate(id: "yoga-nidra", family: .body,
                  weights: [.need(.rest): 2, .need(.sleep): 1.5, .tired: 1.2, .drained: 1, .body(.tired): 1, .evening: 0.5, .body(.tense): 0.5, .morning: -0.5],
                  reason: "The full yogic sleep: deep, guided rest that lowers stress and restores energy – ideal when you have twenty minutes to lie down.",
                  evidence: "Moszeik et al., 2020"),
        Candidate(id: "body-scan-sleep", family: .body,
                  weights: [.need(.sleep): 3, .night: 2, .evening: 1, .body(.tense): 0.5, .body(.restless): 0.5, .morning: -2, .midday: -1],
                  reason: "Slowly moving attention through the body gives a busy mind something gentle to hold – and lets it drift towards sleep.",
                  evidence: "Ong et al., 2014; Black et al., 2015"),
        Candidate(id: "progressive-relaxation", family: .body,
                  weights: [.body(.tense): 3, .body(.restless): 1, .need(.sleep): 1, .need(.calm): 1, .stressed: 0.6],
                  reason: "Tense each muscle group for a few seconds, then let go. Feeling the contrast teaches the body what releasing actually is.",
                  evidence: "Jacobson, 1929; McCallie et al., 2006"),
        Candidate(id: "autogenic-training", family: .body,
                  weights: [.body(.tense): 1.5, .need(.rest): 1, .need(.calm): 0.8, .need(.sleep): 1, .stressed: 0.5],
                  reason: "Heaviness, warmth, a calm heartbeat: simple phrases that switch the body into rest mode – the German classic.",
                  evidence: "Stetter & Kupper, 2002"),
        Candidate(id: "micro-break", family: .body,
                  weights: [.need(.rest): 1.5, .midday: 0.5, .mind(.scattered): 0.5, .tired: 0.5, .body(.tense): 0.3],
                  reason: "Two minutes: eyes off the screen, a few slow breaths, loose shoulders. Even very short breaks restore energy.",
                  evidence: "Albulescu et al., 2022"),
        Candidate(id: "ultra-rest-short", family: .body,
                  weights: [.need(.rest): 1.8, .tired: 1, .midday: 1, .drained: 0.8, .mind(.scattered): 0.3],
                  reason: "A real break: a few minutes of doing nothing, then a little movement. Short breaks restore energy and attention.",
                  evidence: "Albulescu et al., 2022"),

        // Mind
        Candidate(id: "racing-thoughts", family: .mind,
                  weights: [.mind(.racing): 2.5, .mind(.worried): 1.5, .need(.calm): 0.8, .stressed: 0.5],
                  reason: "Made for a spinning head: notice, name and set down the thoughts instead of arguing with them.",
                  evidence: "Mindfulness-based stress reduction"),
        Candidate(id: "leaves-on-a-stream", family: .mind,
                  weights: [.mind(.racing): 2, .mind(.worried): 2, .need(.calm): 0.5, .need(.presence): 0.5],
                  reason: "Put each thought on a leaf and watch it float by. You stop wrestling with worries and see them as thoughts.",
                  evidence: "Acceptance and commitment therapy; Hayes et al., 2006"),
        Candidate(id: "overwhelm-calm", family: .mind,
                  weights: [.stressed: 1.5, .mind(.scattered): 1, .mind(.racing): 1, .need(.calm): 1],
                  reason: "When everything is too much: land in the body, find the one next step, let the rest wait.",
                  evidence: "Mindfulness-based stress reduction"),
        Candidate(id: "anger-cool", family: .mind,
                  weights: [.mind(.irritated): 3, .stressed: 1],
                  reason: "Anger is energy. Cool the body first, then decide what you actually want to do with it.",
                  evidence: "Emotion-regulation research"),
        Candidate(id: "three-minute-space", family: .mind,
                  weights: [.mind(.scattered): 1, .need(.presence): 1.5, .need(.calm): 0.5, .stressed: 0.5, .need(.rest): 0.8],
                  reason: "Three short steps – notice, gather, widen. A full reset in the space of a coffee.",
                  evidence: "MBCT; Segal, Williams & Teasdale"),
        Candidate(id: "focus-primer", family: .mind,
                  weights: [.need(.focus): 3, .mind(.scattered): 1.5, .morning: 0.5],
                  reason: "Count ten breaths, name the one task and the first action – then open it. Even brief meditation sharpens attention.",
                  evidence: "Norris et al., 2018"),
        Candidate(id: "anapanasati", family: .mind,
                  weights: [.need(.focus): 1.5, .need(.presence): 1.5, .calm: 1, .mind(.scattered): 0.5, .mind(.clear): 0.5, .morning: 0.5],
                  reason: "The Buddha's own instruction: rest attention on the breath. Ten minutes trains the very muscle you focus with.",
                  evidence: "Zeidan et al., 2010"),
        Candidate(id: "open-awareness-timer", family: .mind,
                  weights: [.calm: 1.5, .need(.presence): 1.5, .mind(.clear): 1, .body(.relaxed): 0.5],
                  reason: "Nothing to fix right now. Sit in open silence and let everything come and go.",
                  evidence: "Open-monitoring meditation"),
        Candidate(id: "mountain-meditation", family: .mind,
                  weights: [.need(.presence): 1, .calm: 0.5, .body(.restless): 0.5, .mind(.worried): 0.4, .need(.calm): 0.5],
                  reason: "Become the mountain while the weather passes over it – steadiness that doesn't depend on how the day goes.",
                  evidence: "Kabat-Zinn, 1994"),
        Candidate(id: "morning-arrival", family: .mind,
                  weights: [.morning: 0.8, .need(.presence): 1.2, .calm: 0.5, .need(.sleep): -1, .need(.rest): -0.5],
                  reason: "Arrive in the day before it starts pulling at you.",
                  evidence: "Mindfulness practice"),

        // Heart
        Candidate(id: "self-compassion-break", family: .heart,
                  weights: [.mind(.selfCritical): 3, .need(.kindness): 2, .mind(.heavy): 1],
                  reason: "Name the hard moment, remember you're not alone in it, offer yourself a kind word. Self-compassion lowers stress and makes trying again easier.",
                  evidence: "Neff, 2003; Breines & Chen, 2012"),
        Candidate(id: "rain", family: .heart,
                  weights: [.mind(.heavy): 1.5, .mind(.worried): 1, .mind(.selfCritical): 1.5, .need(.kindness): 1.5, .unpleasant: 1],
                  reason: "Recognise, allow, investigate, nurture: a gentle way through a hard feeling instead of around it.",
                  evidence: "Brach, 2019"),
        Candidate(id: "loving-kindness", family: .heart,
                  weights: [.need(.kindness): 2, .mind(.heavy): 1, .mind(.irritated): 0.5, .calm: 0.5],
                  reason: "Wishing yourself and others well. Regular practice builds positive emotion and a sense of connection.",
                  evidence: "Fredrickson et al., 2008"),
        Candidate(id: "evening-gratitude", family: .heart,
                  weights: [.evening: 1.5, .pleasant: 0.5, .need(.kindness): 0.5, .need(.presence): 0.5, .morning: -1],
                  reason: "Close the day by finding what went well. Gratitude practice reliably lifts mood and sleep.",
                  evidence: "Emmons & McCullough, 2003"),
        Candidate(id: "urge-surfing", family: .heart,
                  weights: [.body(.craving): 5],
                  reason: "Ride the urge like a wave: notice where it sits in the body, breathe, and watch it rise, peak and fall. Brief urge-surfing helped smokers smoke less.",
                  evidence: "Bowen & Marlatt, 2009"),

        // Move
        Candidate(id: "walk-reset", family: .move,
                  weights: [.need(.energy): 1.5, .body(.restless): 1.5, .mind(.racing): 0.5, .mind(.foggy): 1, .midday: 0.5, .mind(.heavy): 0.5],
                  reason: "Get outside and walk. A walk in green surroundings measurably quiets rumination.",
                  evidence: "Bratman et al., 2015"),
        Candidate(id: "zhan-zhuang", family: .move,
                  weights: [.need(.energy): 1.5, .mind(.foggy): 1, .body(.restless): 0.5, .morning: 0.5, .tired: 0.5, .need(.presence): 0.5],
                  reason: "Stand like a tree. Qigong standing wakes the body gently and gathers a wandering mind.",
                  evidence: "Qigong tradition"),
        Candidate(id: "afternoon-lift", family: .move,
                  weights: [.need(.energy): 1.5, .drained: 0.5, .midday: 1, .mind(.foggy): 0.5],
                  reason: "A short lift for the afternoon dip: breath, a little movement, back with fresh eyes.",
                  evidence: "Break research; Albulescu et al., 2022"),
        Candidate(id: "kinhin", family: .move,
                  weights: [.body(.restless): 1.5, .need(.presence): 0.5, .mind(.scattered): 0.5],
                  reason: "Zen walking meditation: half a step per breath. When sitting still feels impossible, walk still.",
                  evidence: "Zen tradition"),

        // Visualize
        Candidate(id: "performance-rehearsal", family: .visualize,
                  weights: [.need(.perform): 3, .energized: 0.5, .mind(.worried): 0.5],
                  reason: "Rehearse it in your mind first – in real time, with all senses, including a mistake and how you reset. Mental rehearsal improves real performance.",
                  evidence: "Holmes & Collins, 2001"),
        Candidate(id: "woop", family: .visualize,
                  weights: [.need(.perform): 1, .energized: 1.5, .pleasant: 0.5, .morning: 0.5, .need(.focus): 0.5],
                  reason: "Wish, outcome, obstacle, plan. Seeing the obstacle next to the goal – and an if-then plan – turns energy into action.",
                  evidence: "Oettingen, 2014"),
        Candidate(id: "best-possible-self", family: .visualize,
                  weights: [.energized: 1, .pleasant: 1, .mind(.heavy): 0.5, .need(.kindness): 0.4, .morning: 0.5],
                  reason: "Picture your life a year from now, when things went as well as they realistically could. It reliably raises optimism.",
                  evidence: "King, 2001; Peters et al., 2010"),
        Candidate(id: "process-rehearsal", family: .visualize,
                  weights: [.need(.focus): 1, .need(.perform): 1.5, .mind(.worried): 0.5, .morning: 0.3, .need(.rest): -1, .need(.sleep): -1, .need(.kindness): -0.5],
                  reason: "Walk through the steps, not just the finish line. Rehearsing the process beats imagining the result.",
                  evidence: "Pham & Taylor, 1999"),
        Candidate(id: "tomorrow-rehearsal", family: .visualize,
                  weights: [.evening: 1.5, .night: 0.5, .mind(.worried): 0.5, .need(.sleep): 0.3, .need(.perform): 0.5],
                  reason: "Close today and walk through a good tomorrow, with one if-then plan. Planning ahead lets the mind let go at night.",
                  evidence: "Scullin et al., 2018; Gollwitzer, 1999"),
        Candidate(id: "confidence-anchor", family: .visualize,
                  weights: [.need(.perform): 1.5, .mind(.selfCritical): 0.5, .mind(.heavy): 0.5],
                  reason: "Relive a real win in detail and anchor the feeling. Remembering past mastery is the strongest source of confidence.",
                  evidence: "Bandura, 1997"),
        Candidate(id: "safe-place", family: .visualize,
                  weights: [.mind(.worried): 1, .stressed: 0.5, .need(.calm): 1],
                  reason: "Build a calm place with all your senses – somewhere your mind can return to in seconds.",
                  evidence: "Guided imagery research"),
    ]
}
