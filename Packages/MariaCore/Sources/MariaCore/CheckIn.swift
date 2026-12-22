import Foundation

// MARK: - Answers

/// What's going on in the head right now. Several can be true at once.
public enum MindState: String, Codable, CaseIterable, Sendable, Identifiable {
    case racing, worried, scattered, foggy, heavy, selfCritical = "self_critical", irritated, clear

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .racing: return tr("Racing", "Gedanken rasen")
        case .worried: return tr("Worried", "Besorgt")
        case .scattered: return tr("Scattered", "Zerstreut")
        case .foggy: return tr("Foggy", "Benebelt")
        case .heavy: return tr("Heavy", "Schwer")
        case .selfCritical: return tr("Hard on myself", "Streng mit mir")
        case .irritated: return tr("Irritated", "Gereizt")
        case .clear: return tr("Clear", "Klar")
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
        case .tense: return tr("Tense", "Angespannt")
        case .restless: return tr("Restless", "Unruhig")
        case .shallowBreath: return tr("Tight chest", "Enge Brust")
        case .tired: return tr("Tired", "Müde")
        case .craving: return tr("Craving", "Verlangen")
        case .relaxed: return tr("At ease", "Entspannt")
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
        case .calm: return tr("Calm down", "Runterkommen")
        case .focus: return tr("Focus", "Fokus")
        case .energy: return tr("Energy", "Energie")
        case .rest: return tr("Recharge", "Auftanken")
        case .sleep: return tr("Sleep", "Schlaf")
        case .kindness: return tr("Feel better", "Mir guttun")
        case .perform: return tr("Get ready", "Bereit werden")
        case .presence: return tr("Just be here", "Einfach da sein")
        }
    }

    public var detail: String {
        switch self {
        case .calm: return tr("Slow the system down", "Das System herunterfahren")
        case .focus: return tr("Gather a scattered mind", "Zerstreute Gedanken sammeln")
        case .energy: return tr("Wake up without coffee", "Wach werden ohne Kaffee")
        case .rest: return tr("Deep rest, then go on", "Tief ruhen, dann weiter")
        case .sleep: return tr("Wind down for the night", "Abschalten für die Nacht")
        case .kindness: return tr("Lift the mood, be kind", "Stimmung heben, gut zu mir sein")
        case .perform: return tr("Before a big moment", "Vor einem großen Moment")
        case .presence: return tr("Sit, nothing to fix", "Sitzen, nichts muss anders sein")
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
        case .stressed: return tr("Wound up", "Unter Strom")
        case .energized: return tr("Charged", "Energiegeladen")
        case .drained: return tr("Running low", "Auf Reserve")
        case .calm: return tr("Settled", "Gelassen")
        case .steady: return tr("In between", "Dazwischen")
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
        let german = AppLanguage.current == .de
        let mind = MindState.allCases.filter { answers.mind.contains($0) && $0 != .clear }
        if !mind.isEmpty {
            if german {
                parts.append(mind.prefix(2).map { germanMindPhrase($0) }.joined(separator: " & "))
            } else {
                parts.append(mind.prefix(2).map { $0 == .selfCritical ? "self-critical" : $0.title.lowercased() }.joined(separator: " & ") + " mind")
            }
        } else if answers.mind.contains(.clear) {
            parts.append(tr("clear mind", "klarer Kopf"))
        }
        let body = BodyState.allCases.filter { answers.body.contains($0) && $0 != .relaxed }
        if !body.isEmpty {
            parts.append(body.prefix(2).map { state -> String in
                switch state {
                case .tense: return tr("tense body", "angespannter Körper")
                case .restless: return tr("restless body", "unruhiger Körper")
                case .shallowBreath: return tr("tight chest", "enge Brust")
                case .tired: return tr("tired body", "müder Körper")
                case .craving: return tr("craving", "Verlangen")
                case .relaxed: return tr("body at ease", "entspannter Körper")
                }
            }.joined(separator: " & "))
        } else if answers.body.contains(.relaxed) {
            parts.append(tr("body at ease", "entspannter Körper"))
        }
        return ([quadrant.title] + parts).joined(separator: " · ")
    }

    /// "rasende Gedanken & Sorgen" reads better in German than adjectives in front of one noun.
    private static func germanMindPhrase(_ state: MindState) -> String {
        switch state {
        case .racing: return "rasende Gedanken"
        case .worried: return "Sorgen"
        case .scattered: return "zerstreut"
        case .foggy: return "Nebel im Kopf"
        case .heavy: return "schwere Gedanken"
        case .selfCritical: return "Selbstkritik"
        case .irritated: return "gereizt"
        case .clear: return "klarer Kopf"
        }
    }

    static func insight(for answers: CheckInAnswers, quadrant: CheckInQuadrant) -> String {
        if answers.body.contains(.craving) {
            return tr("Urges rise, peak and pass – usually within minutes. You don't have to act on this one.",
                      "Ein Verlangen steigt an, erreicht seinen Höhepunkt und ebbt wieder ab – meist innerhalb weniger Minuten. Diesem hier musst du nicht nachgeben.")
        }
        if answers.mind.contains(.selfCritical) {
            return tr("The inner critic is loud. Kindness often helps more than pushing harder – it is also what helps you try again.",
                      "Der innere Kritiker ist laut. Freundlichkeit hilft oft mehr als noch mehr Druck – und sie hilft dir auch, es noch einmal zu versuchen.")
        }
        switch quadrant {
        case .stressed:
            if answers.need == .perform {
                return tr("Some activation helps you perform. The aim is steady, not flat.",
                          "Etwas Anspannung hilft dir, Leistung zu bringen. Das Ziel ist ruhig und wach, nicht schlapp.")
            }
            return tr("Your system is revved up. Calm the body first – the mind follows the breath.",
                      "Dein System läuft auf Hochtouren. Beruhige zuerst den Körper – der Kopf folgt dem Atem.")
        case .energized:
            return tr("Good energy. Point it somewhere: one clear intention beats a busy mind.",
                      "Gute Energie. Gib ihr eine Richtung: Eine klare Absicht ist mehr wert als ein voller Kopf.")
        case .drained:
            if answers.need == .energy {
                return tr("Low battery. Movement and brisk breath can wake you more than willpower alone.",
                          "Akku fast leer. Bewegung und kräftiges Atmen können dich wacher machen als Willenskraft allein.")
            }
            return tr("You're running low. Deep rest restores more than pushing through.",
                      "Du läufst auf Reserve. Tiefe Ruhe gibt dir mehr zurück als Durchhalten.")
        case .calm:
            return tr("A settled moment – a good time to practise attention itself.",
                      "Ein ruhiger Moment – eine gute Zeit, die Aufmerksamkeit selbst zu üben.")
        case .steady:
            return tr("Somewhere in the middle. A short practice can give the day a good direction.",
                      "Irgendwo in der Mitte. Eine kurze Übung kann dem Tag eine gute Richtung geben.")
        }
    }

    // MARK: Candidates

    /// Computed, so reasons and evidence follow the app language.
    static var candidates: [Candidate] { [
        // Breath
        Candidate(id: "physiological-sigh", family: .breath,
                  weights: [.stressed: 2, .wired: 0.5, .body(.shallowBreath): 1.5, .mind(.racing): 0.5, .need(.calm): 1.2, .need(.perform): 0.5],
                  reason: tr("Two inhales through the nose, one long exhale through the mouth. A fast way to downshift in real time, right where you are.",
                             "Zweimal durch die Nase einatmen, einmal lang durch den Mund ausatmen. Ein schneller Weg, sofort herunterzuschalten – genau da, wo du gerade bist."),
                  evidence: "Balban et al., 2023"),
        Candidate(id: "cyclic-sighing", family: .breath,
                  weights: [.stressed: 2, .unpleasant: 1, .body(.shallowBreath): 1.5, .mind(.worried): 1, .mind(.racing): 0.5, .need(.calm): 1.6, .need(.kindness): 0.5, .body(.craving): 0.5, .need(.rest): 0.6, .need(.sleep): 0.5],
                  reason: tr("Five minutes of long, slow exhales. In a Stanford study this improved mood and calmed breathing more than mindfulness meditation did.",
                             "Fünf Minuten lange, langsame Ausatmung. In einer Stanford-Studie hob das die Stimmung und beruhigte die Atmung stärker als Achtsamkeitsmeditation."),
                  evidence: "Balban et al., 2023"),
        Candidate(id: "box-breathing", family: .breath,
                  weights: [.stressed: 1, .need(.calm): 0.8, .need(.perform): 1.4, .need(.focus): 0.8, .mind(.scattered): 0.5, .mind(.irritated): 0.5],
                  reason: tr("Four equal sides – in, hold, out, hold. It steadies the nerves while keeping you alert, which is why athletes and first responders use it under pressure.",
                             "Vier gleiche Seiten – ein, halten, aus, halten. Das beruhigt die Nerven und hält dich trotzdem wach; deshalb nutzen Sportler und Einsatzkräfte diese Atmung unter Druck."),
                  evidence: tr("Paced-breathing research; Röttger et al., 2021", "Forschung zu getakteter Atmung; Röttger et al., 2021")),
        Candidate(id: "relax-478", family: .breath,
                  weights: [.need(.sleep): 2, .night: 1, .evening: 0.5, .stressed: 0.8, .mind(.racing): 0.5, .morning: -0.5],
                  reason: tr("The long hold and longer exhale can slow the heart and help the body let go – a classic for falling asleep.",
                             "Das lange Halten und die noch längere Ausatmung können das Herz verlangsamen und dem Körper helfen loszulassen – ein Klassiker zum Einschlafen."),
                  evidence: tr("Slow-breathing research; Zaccaro et al., 2018", "Forschung zu langsamer Atmung; Zaccaro et al., 2018")),
        Candidate(id: "coherent-breathing", family: .breath,
                  weights: [.stressed: 1, .mind(.worried): 1, .need(.calm): 1.3, .body(.restless): 0.5, .need(.focus): 0.4, .unpleasant: 0.3],
                  reason: tr("About six breaths a minute – the pace where heart rate and breath fall into rhythm and heart-rate variability rises.",
                             "Etwa sechs Atemzüge pro Minute – das Tempo, in dem Herzschlag und Atem in einen gemeinsamen Rhythmus finden und die Herzratenvariabilität steigt."),
                  evidence: "Lehrer & Gevirtz, 2014"),
        Candidate(id: "kapalabhati", family: .breath,
                  weights: [.need(.energy): 2.5, .mind(.foggy): 1.5, .tired: 0.5, .morning: 0.4, .night: -3, .evening: -1.5, .stressed: -2, .body(.shallowBreath): -1, .mind(.worried): -1,
                            .need(.rest): -2, .need(.sleep): -3, .need(.calm): -2, .need(.kindness): -1, .need(.presence): -1],
                  reason: tr("Short, sharp exhales through the nose wake the body up within minutes – energy without coffee. Skip it if you're pregnant, have high blood pressure or feel dizzy.",
                             "Kurze, kräftige Ausatmungen durch die Nase machen den Körper in wenigen Minuten wach – Energie ohne Kaffee. Verzichte darauf, wenn du schwanger bist, hohen Blutdruck hast oder dir schwindelig ist."),
                  evidence: tr("Traditional yoga practice", "Traditionelle Yoga-Praxis")),

        // Body
        Candidate(id: "nsdr-10", family: .body,
                  weights: [.tired: 1.5, .drained: 1.5, .need(.rest): 2.5, .midday: 1, .mind(.foggy): 1, .body(.tired): 1.2, .need(.energy): 0.5, .night: -0.8],
                  reason: tr("Ten minutes of guided deep rest lying down. Many people come back clearer than after scrolling – a nap without the grogginess.",
                             "Zehn Minuten geführte Tiefenruhe im Liegen. Viele kommen klarer zurück als nach dem Scrollen – ein Nickerchen ohne Benommenheit."),
                  evidence: "Yoga nidra / NSDR; Kjaer et al., 2002"),
        Candidate(id: "yoga-nidra", family: .body,
                  weights: [.need(.rest): 2, .need(.sleep): 1.5, .tired: 1.2, .drained: 1, .body(.tired): 1, .evening: 0.5, .body(.tense): 0.5, .morning: -0.5],
                  reason: tr("The full yogic sleep: deep, guided rest that lowered stress and restored energy in studies – ideal when you have twenty minutes to lie down.",
                             "Der volle yogische Schlaf: tiefe, geführte Ruhe, die in Studien Stress senkte und Energie zurückgab – ideal, wenn du zwanzig Minuten zum Hinlegen hast."),
                  evidence: "Moszeik et al., 2020"),
        Candidate(id: "body-scan-sleep", family: .body,
                  weights: [.need(.sleep): 3, .night: 2, .evening: 1, .body(.tense): 0.5, .body(.restless): 0.5, .morning: -2, .midday: -1],
                  reason: tr("Slowly moving attention through the body gives a busy mind something gentle to hold – and lets it drift towards sleep.",
                             "Wenn die Aufmerksamkeit langsam durch den Körper wandert, bekommt ein voller Kopf etwas Sanftes zum Festhalten – und kann in den Schlaf hinübergleiten."),
                  evidence: "Ong et al., 2014; Black et al., 2015"),
        Candidate(id: "progressive-relaxation", family: .body,
                  weights: [.body(.tense): 3, .body(.restless): 1, .need(.sleep): 1, .need(.calm): 1, .stressed: 0.6],
                  reason: tr("Tense each muscle group for a few seconds, then let go. Feeling the contrast teaches the body what releasing actually is.",
                             "Spanne jede Muskelgruppe ein paar Sekunden an, dann lass los. Den Unterschied zu spüren lehrt den Körper, was Loslassen wirklich ist."),
                  evidence: "Jacobson, 1929; McCallie et al., 2006"),
        Candidate(id: "autogenic-training", family: .body,
                  weights: [.body(.tense): 1.5, .need(.rest): 1, .need(.calm): 0.8, .need(.sleep): 1, .stressed: 0.5],
                  reason: tr("Heaviness, warmth, a calm heartbeat: simple phrases that can help the body settle into rest – the German classic.",
                             "Schwere, Wärme, ein ruhiger Herzschlag: einfache Formeln, die dem Körper helfen können, in Ruhe zu kommen – der Klassiker aus Deutschland."),
                  evidence: "Stetter & Kupper, 2002"),
        Candidate(id: "micro-break", family: .body,
                  weights: [.need(.rest): 1.5, .midday: 0.5, .mind(.scattered): 0.5, .tired: 0.5, .body(.tense): 0.3],
                  reason: tr("Two minutes: eyes off the screen, a few slow breaths, loose shoulders. Even short breaks can restore energy.",
                             "Zwei Minuten: Blick weg vom Bildschirm, ein paar langsame Atemzüge, lockere Schultern. Schon kurze Pausen können Energie zurückgeben."),
                  evidence: "Albulescu et al., 2022"),
        Candidate(id: "ultra-rest-short", family: .body,
                  weights: [.need(.rest): 1.8, .tired: 1, .midday: 1, .drained: 0.8, .mind(.scattered): 0.3],
                  reason: tr("A real break: a few minutes of doing nothing, then a little movement. Even short breaks can restore energy and attention.",
                             "Eine echte Pause: ein paar Minuten nichts tun, dann ein wenig Bewegung. Schon kurze Pausen können Energie und Aufmerksamkeit zurückgeben."),
                  evidence: "Albulescu et al., 2022"),

        // Mind
        Candidate(id: "racing-thoughts", family: .mind,
                  weights: [.mind(.racing): 2.5, .mind(.worried): 1.5, .need(.calm): 0.8, .stressed: 0.5],
                  reason: tr("Made for a spinning head: notice, name and set down the thoughts instead of arguing with them.",
                             "Gemacht für einen Kopf, der sich dreht: Gedanken bemerken, benennen und ablegen, statt mit ihnen zu streiten."),
                  evidence: tr("Mindfulness-based stress reduction", "Achtsamkeitsbasierte Stressreduktion (MBSR)")),
        Candidate(id: "leaves-on-a-stream", family: .mind,
                  weights: [.mind(.racing): 2, .mind(.worried): 2, .need(.calm): 0.5, .need(.presence): 0.5],
                  reason: tr("Put each thought on a leaf and watch it float by. You stop wrestling with worries and see them as thoughts.",
                             "Leg jeden Gedanken auf ein Blatt und sieh zu, wie es vorbeitreibt. Du hörst auf, mit Sorgen zu ringen, und erkennst sie als Gedanken."),
                  evidence: tr("Acceptance and commitment therapy; Hayes et al., 2006", "Akzeptanz- und Commitment-Therapie; Hayes et al., 2006")),
        Candidate(id: "overwhelm-calm", family: .mind,
                  weights: [.stressed: 1.5, .mind(.scattered): 1, .mind(.racing): 1, .need(.calm): 1],
                  reason: tr("When everything is too much: land in the body, find the one next step, let the rest wait.",
                             "Wenn alles zu viel ist: im Körper landen, den einen nächsten Schritt finden, den Rest warten lassen."),
                  evidence: tr("Mindfulness-based stress reduction", "Achtsamkeitsbasierte Stressreduktion (MBSR)")),
        Candidate(id: "anger-cool", family: .mind,
                  weights: [.mind(.irritated): 3, .stressed: 1],
                  reason: tr("Anger is energy. Cool the body first, then decide what you actually want to do with it.",
                             "Wut ist Energie. Kühl zuerst den Körper ab, dann entscheide, was du wirklich damit tun willst."),
                  evidence: tr("Emotion-regulation research", "Forschung zur Emotionsregulation")),
        Candidate(id: "three-minute-space", family: .mind,
                  weights: [.mind(.scattered): 1, .need(.presence): 1.5, .need(.calm): 0.5, .stressed: 0.5, .need(.rest): 0.8],
                  reason: tr("Three short steps – notice, gather, widen. A full reset in the space of a coffee.",
                             "Drei kurze Schritte – wahrnehmen, sammeln, weiten. Ein kompletter Neustart in der Zeit eines Kaffees."),
                  evidence: "MBCT; Segal, Williams & Teasdale"),
        Candidate(id: "focus-primer", family: .mind,
                  weights: [.need(.focus): 3, .mind(.scattered): 1.5, .morning: 0.5],
                  reason: tr("Count ten breaths, name the one task and the first action – then open it. Even brief meditation can sharpen attention.",
                             "Zähl zehn Atemzüge, benenne die eine Aufgabe und den ersten Handgriff – dann fang an. Schon kurze Meditation kann die Aufmerksamkeit schärfen."),
                  evidence: "Norris et al., 2018"),
        Candidate(id: "anapanasati", family: .mind,
                  weights: [.need(.focus): 1.5, .need(.presence): 1.5, .calm: 1, .mind(.scattered): 0.5, .mind(.clear): 0.5, .morning: 0.5],
                  reason: tr("Rest attention on the breath. Ten minutes train the very skill you focus with – an instruction from the Buddhist tradition.",
                             "Lass die Aufmerksamkeit auf dem Atem ruhen. Zehn Minuten üben genau die Fähigkeit, mit der du dich fokussierst – eine Anleitung aus der buddhistischen Tradition."),
                  evidence: "Zeidan et al., 2010"),
        Candidate(id: "open-awareness-timer", family: .mind,
                  weights: [.calm: 1.5, .need(.presence): 1.5, .mind(.clear): 1, .body(.relaxed): 0.5],
                  reason: tr("Nothing to fix right now. Sit in open silence and let everything come and go.",
                             "Gerade gibt es nichts zu reparieren. Sitz in offener Stille und lass alles kommen und gehen."),
                  evidence: tr("Open-monitoring meditation", "Open-Monitoring-Meditation")),
        Candidate(id: "mountain-meditation", family: .mind,
                  weights: [.need(.presence): 1, .calm: 0.5, .body(.restless): 0.5, .mind(.worried): 0.4, .need(.calm): 0.5],
                  reason: tr("Become the mountain while the weather passes over it – steadiness that doesn't depend on how the day goes.",
                             "Werde zum Berg, während das Wetter über ihn hinwegzieht – eine Beständigkeit, die nicht davon abhängt, wie der Tag läuft."),
                  evidence: "Kabat-Zinn, 1994"),
        Candidate(id: "morning-arrival", family: .mind,
                  weights: [.morning: 0.8, .need(.presence): 1.2, .calm: 0.5, .need(.sleep): -1, .need(.rest): -0.5],
                  reason: tr("Arrive in the day before it starts pulling at you.",
                             "Komm im Tag an, bevor er an dir zu ziehen beginnt."),
                  evidence: tr("Mindfulness practice", "Achtsamkeitspraxis")),

        // Heart
        Candidate(id: "self-compassion-break", family: .heart,
                  weights: [.mind(.selfCritical): 3, .need(.kindness): 2, .mind(.heavy): 1],
                  reason: tr("Name the hard moment, remember you're not alone in it, offer yourself a kind word. Self-compassion can lower stress and make trying again easier.",
                             "Benenne den schweren Moment, erinnere dich, dass du damit nicht allein bist, und schenk dir ein freundliches Wort. Selbstmitgefühl kann Stress senken und es leichter machen, es noch einmal zu versuchen."),
                  evidence: "Neff, 2003; Breines & Chen, 2012"),
        Candidate(id: "rain", family: .heart,
                  weights: [.mind(.heavy): 1.5, .mind(.worried): 1, .mind(.selfCritical): 1.5, .need(.kindness): 1.5, .unpleasant: 1],
                  reason: tr("Recognise, allow, investigate, nurture: a gentle way through a hard feeling instead of around it.",
                             "Erkennen, zulassen, erforschen, umsorgen: ein sanfter Weg durch ein schweres Gefühl hindurch statt um es herum."),
                  evidence: "Brach, 2019"),
        Candidate(id: "loving-kindness", family: .heart,
                  weights: [.need(.kindness): 2, .mind(.heavy): 1, .mind(.irritated): 0.5, .calm: 0.5],
                  reason: tr("Wishing yourself and others well. Regular practice can build positive emotion and a sense of connection.",
                             "Dir selbst und anderen Gutes wünschen. Regelmäßig geübt kann das positive Gefühle und das Gefühl von Verbundenheit stärken."),
                  evidence: "Fredrickson et al., 2008"),
        Candidate(id: "evening-gratitude", family: .heart,
                  weights: [.evening: 1.5, .pleasant: 0.5, .need(.kindness): 0.5, .need(.presence): 0.5, .morning: -1],
                  reason: tr("Close the day by finding what went well. In studies, practising gratitude lifted mood and sleep.",
                             "Schließ den Tag ab, indem du findest, was gut gelaufen ist. Dankbarkeit zu üben hob in Studien Stimmung und Schlaf."),
                  evidence: "Emmons & McCullough, 2003"),
        Candidate(id: "urge-surfing", family: .heart,
                  weights: [.body(.craving): 5],
                  reason: tr("Ride the urge like a wave: notice where it sits in the body, breathe, and watch it rise, peak and fall. Brief urge-surfing helped smokers smoke less.",
                             "Reite das Verlangen wie eine Welle: Spür, wo es im Körper sitzt, atme und sieh zu, wie es ansteigt, seinen Höhepunkt erreicht und abflacht. Schon kurzes Urge-Surfing half Rauchenden, weniger zu rauchen."),
                  evidence: "Bowen & Marlatt, 2009"),

        // Move
        Candidate(id: "walk-reset", family: .move,
                  weights: [.need(.energy): 1.5, .body(.restless): 1.5, .mind(.racing): 0.5, .mind(.foggy): 1, .midday: 0.5, .mind(.heavy): 0.5],
                  reason: tr("Get outside and walk. A walk in green surroundings quieted rumination in a study.",
                             "Raus an die Luft und los. Ein Spaziergang im Grünen dämpfte in einer Studie das Grübeln."),
                  evidence: "Bratman et al., 2015"),
        Candidate(id: "zhan-zhuang", family: .move,
                  weights: [.need(.energy): 1.5, .mind(.foggy): 1, .body(.restless): 0.5, .morning: 0.5, .tired: 0.5, .need(.presence): 0.5],
                  reason: tr("Stand like a tree. Qigong standing wakes the body gently and gathers a wandering mind.",
                             "Steh wie ein Baum. Das Stehen im Qigong weckt den Körper sanft und sammelt einen wandernden Geist."),
                  evidence: tr("Qigong tradition", "Qigong-Tradition")),
        Candidate(id: "afternoon-lift", family: .move,
                  weights: [.need(.energy): 1.5, .drained: 0.5, .midday: 1, .mind(.foggy): 0.5],
                  reason: tr("A short lift for the afternoon dip: breath, a little movement, back with fresh eyes.",
                             "Ein kleiner Schub fürs Nachmittagstief: Atem, ein wenig Bewegung, zurück mit frischem Blick."),
                  evidence: tr("Break research; Albulescu et al., 2022", "Pausenforschung; Albulescu et al., 2022")),
        Candidate(id: "kinhin", family: .move,
                  weights: [.body(.restless): 1.5, .need(.presence): 0.5, .mind(.scattered): 0.5],
                  reason: tr("Walking meditation: half a step per breath. When sitting still won't work, walk still.",
                             "Gehmeditation: ein halber Schritt pro Atemzug. Wenn Stillsitzen gerade nicht geht, geh still."),
                  evidence: tr("Zen tradition", "Zen-Tradition")),

        // Visualize
        Candidate(id: "performance-rehearsal", family: .visualize,
                  weights: [.need(.perform): 3, .energized: 0.5, .mind(.worried): 0.5],
                  reason: tr("Rehearse it in your mind first – in real time, with all senses, including a mistake and how you reset. Mental rehearsal can improve real performance.",
                             "Spiel es zuerst im Kopf durch – in Echtzeit, mit allen Sinnen, samt einem Fehler und wie du dich wieder fängst. Mentales Proben kann die echte Leistung verbessern."),
                  evidence: "Holmes & Collins, 2001"),
        Candidate(id: "woop", family: .visualize,
                  weights: [.need(.perform): 1, .energized: 1.5, .pleasant: 0.5, .morning: 0.5, .need(.focus): 0.5],
                  reason: tr("Wish, outcome, obstacle, plan. Seeing the obstacle next to the goal – and an if-then plan – turns energy into action.",
                             "Wunsch, Ergebnis, Hindernis, Plan. Wenn du das Hindernis neben dem Ziel siehst – und einen Wenn-dann-Plan hast –, wird aus Energie Handeln."),
                  evidence: "Oettingen, 2014"),
        Candidate(id: "best-possible-self", family: .visualize,
                  weights: [.energized: 1, .pleasant: 1, .mind(.heavy): 0.5, .need(.kindness): 0.4, .morning: 0.5],
                  reason: tr("Picture your life a year from now, when things went as well as they realistically could. In studies it raised optimism.",
                             "Stell dir dein Leben in einem Jahr vor, wenn alles so gut gelaufen ist, wie es realistisch möglich war. In Studien stärkte das den Optimismus."),
                  evidence: "King, 2001; Peters et al., 2010"),
        Candidate(id: "process-rehearsal", family: .visualize,
                  weights: [.need(.focus): 1, .need(.perform): 1.5, .mind(.worried): 0.5, .morning: 0.3, .need(.rest): -1, .need(.sleep): -1, .need(.kindness): -0.5],
                  reason: tr("Walk through the steps, not just the finish line. Rehearsing the process often helps more than imagining the result.",
                             "Geh die Schritte durch, nicht nur die Ziellinie. Den Weg zu proben hilft oft mehr, als sich nur das Ergebnis vorzustellen."),
                  evidence: "Pham & Taylor, 1999"),
        Candidate(id: "tomorrow-rehearsal", family: .visualize,
                  weights: [.evening: 1.5, .night: 0.5, .mind(.worried): 0.5, .need(.sleep): 0.3, .need(.perform): 0.5],
                  reason: tr("Close today and walk through a good tomorrow, with one if-then plan. Planning ahead lets the mind let go at night.",
                             "Schließ den heutigen Tag ab und geh einen guten nächsten Tag durch, mit einem Wenn-dann-Plan. Vorausplanen hilft dem Kopf, nachts loszulassen."),
                  evidence: "Scullin et al., 2018; Gollwitzer, 1999"),
        Candidate(id: "confidence-anchor", family: .visualize,
                  weights: [.need(.perform): 1.5, .mind(.selfCritical): 0.5, .mind(.heavy): 0.5],
                  reason: tr("Relive a real win in detail and anchor the feeling. Remembering past mastery is considered the strongest source of confidence (Bandura).",
                             "Erlebe einen echten Erfolg noch einmal im Detail und verankere das Gefühl. Die Erinnerung an das, was du schon gemeistert hast, gilt als stärkste Quelle für Selbstvertrauen (Bandura)."),
                  evidence: "Bandura, 1997"),
        Candidate(id: "safe-place", family: .visualize,
                  weights: [.mind(.worried): 1, .stressed: 0.5, .need(.calm): 1],
                  reason: tr("Build a calm place with all your senses – somewhere your mind can return to in seconds.",
                             "Bau dir mit allen Sinnen einen ruhigen Ort – einen Ort, an den dein Geist in Sekunden zurückkehren kann."),
                  evidence: tr("Guided imagery research", "Forschung zu geführter Imagination")),
    ] }
}
