import Foundation

/// How someone wants to do a practice that contains breathing:
/// as written (guided intro and closing) or quick (a short intro, then straight into breathing, no outro),
/// and how many cycles each breathing part lasts.
public struct BreathingOptions: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable, Identifiable {
        case guided
        case quick

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .guided: return tr("Guided", "Geführt")
            case .quick: return tr("Quick", "Schnell")
            }
        }

        public var detail: String {
            switch self {
            case .guided: return tr("With the full introduction and closing.", "Mit vollständiger Einleitung und Abschluss.")
            case .quick: return tr("A short intro, then straight into breathing. No outro.", "Kurze Einleitung, dann direkt ins Atmen. Kein Ausklang.")
            }
        }
    }

    public var mode: Mode
    /// Cycles for each breathing part, in order of appearance. 0 (or missing) = as written.
    public var cycles: [Int]

    public init(mode: Mode = .guided, cycles: [Int] = []) {
        self.mode = mode
        self.cycles = cycles
    }

    enum CodingKeys: String, CodingKey { case mode, cycles }

    /// Lenient: stored per practice and sent to the watch, which may run another app version.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = c.routineValue(.mode, default: .guided)
        cycles = c.routineValue(.cycles, default: [])
    }

    public static let standard = BreathingOptions()

    public var isStandard: Bool { mode == .guided && cycles.allSatisfy { $0 <= 0 } }

    /// Chosen cycles for the n-th breathing part, nil = as written.
    public func cycles(at ordinal: Int) -> Int? {
        guard cycles.indices.contains(ordinal), cycles[ordinal] > 0 else { return nil }
        return cycles[ordinal]
    }

    public mutating func setCycles(_ value: Int?, at ordinal: Int) {
        guard ordinal >= 0 else { return }
        while cycles.count <= ordinal { cycles.append(0) }
        cycles[ordinal] = max(0, value ?? 0)
        while let last = cycles.last, last <= 0 { cycles.removeLast() }
    }

    /// Spoken in the quick intro: "In for four, hold for seven, out for eight. Follow the circle."
    public static func introText(for pattern: BreathPattern) -> String {
        let german = AppLanguage.current == .de
        if pattern.topUp > 0 {
            return german
                ? "Atme durch die Nase ein, nimm noch einen kleinen Schluck Luft dazu, dann lang und langsam aus. Folge dem Kreis."
                : "Breathe in through the nose, sip in a little more, then one long, slow breath out. Follow the circle."
        }
        if german {
            var parts = ["\(spokenNumber(pattern.inhale, german: true)) ein"]
            if pattern.holdIn > 0 { parts.append("\(spokenNumber(pattern.holdIn, german: true)) halten") }
            parts.append("\(spokenNumber(pattern.exhale, german: true)) aus")
            if pattern.holdOut > 0 { parts.append("\(spokenNumber(pattern.holdOut, german: true)) halten") }
            let sentence = parts.joined(separator: ", ")
            return sentence.prefix(1).uppercased() + sentence.dropFirst() + ". Folge dem Kreis."
        }
        var parts = ["In for \(spokenNumber(pattern.inhale))"]
        if pattern.holdIn > 0 { parts.append("hold for \(spokenNumber(pattern.holdIn))") }
        parts.append("out for \(spokenNumber(pattern.exhale))")
        if pattern.holdOut > 0 { parts.append("hold for \(spokenNumber(pattern.holdOut))") }
        return parts.joined(separator: ", ") + ". Follow the circle."
    }

    static func spokenNumber(_ value: Double, german: Bool = false) -> String {
        let language: AppLanguage = german ? .de : .en
        let whole = Int(value)
        let fraction = value - Double(whole)
        guard whole >= 0, whole <= 20 else { return String(format: "%g", value) }
        let word = language.numberWord(whole)
        if abs(fraction) < 0.01 { return word }
        if abs(fraction - 0.5) < 0.01 {
            if german { return whole == 0 ? "eine halbe Sekunde" : word + "einhalb" }
            return whole == 0 ? "half a second" : "\(word) and a half"
        }
        return String(format: "%g", value)
    }

    /// Stable id of the quick intro, so lists and clip caches don't see a new segment on every render.
    static let introID = UUID(uuidString: "6D617269-6171-7569-636B-696E74726F00")!
}

extension BreathPattern {
    /// A good number of cycles when nothing else is chosen (4-7-8: four breaths, as Andrew Weil teaches it).
    public var suggestedCycles: Int {
        switch self {
        case .relax478: return 4
        case .box: return 10
        case .coherent: return 27
        case .sigh: return 10
        case .longExhale: return 18
        case .energize: return 20
        default:
            guard cycleDuration > 0 else { return 10 }
            return max(3, Int((180 / cycleDuration).rounded()))
        }
    }
}

extension PracticeSpec {
    /// Indices of the breathing segments.
    public var breathingSegmentIndices: [Int] {
        segments.indices.filter { segments[$0].kind == .breathe }
    }

    public var hasBreathing: Bool { segments.contains { $0.kind == .breathe } }

    /// Breathing is the heart of the practice – then a quick version (short intro, straight into breathing) makes sense.
    public var isBreathingFocused: Bool {
        let indices = breathingSegmentIndices
        guard !indices.isEmpty else { return false }
        let breathing = indices.reduce(0) { $0 + segments[$1].duration }
        return kind == .breathing || breathing >= duration * 0.5
    }

    /// Whole cycles a breathing segment has as written (at least one).
    public func writtenCycles(ofSegment index: Int) -> Int {
        guard segments.indices.contains(index) else { return 1 }
        let pattern = segments[index].breath ?? .coherent
        return max(1, pattern.cycles(in: segments[index].duration + 0.01))
    }

    /// The practice the way someone wants to do it. Cues move with their segment; cues in removed parts are dropped.
    public func applying(_ options: BreathingOptions) -> PracticeSpec {
        let breathing = breathingSegmentIndices
        guard !breathing.isEmpty, !options.isStandard else { return self }

        var resized = segments
        for (ordinal, index) in breathing.enumerated() {
            guard let n = options.cycles(at: ordinal) else { continue }
            let pattern = segments[index].breath ?? .coherent
            resized[index].duration = (Double(max(1, n)) * pattern.cycleDuration * 10).rounded() / 10
        }

        var kept: [(original: Int?, segment: Segment)] = []
        if options.mode == .quick && isBreathingFocused {
            let first = segments[breathing[0]]
            let pattern = first.breath ?? .coherent
            let text = BreathingOptions.introText(for: pattern)
            let spoken = SpeechScript.estimatedDuration(text, style: first.style ?? style)
            let introLength = (Timeline.bellToVoiceGap + spoken + 1.5).rounded(.up)
            kept.append((nil, Segment(id: BreathingOptions.introID, kind: .speak, title: tr("Ready", "Bereit"), duration: introLength, text: text, caption: pattern.summary, bell: BellPlan(atStart: true))))
            for (ordinal, index) in breathing.enumerated() {
                var segment = resized[index]
                // The intro already explained the rhythm; later parts only get a bell to mark the change.
                segment.text = ""
                segment.bell.atStart = ordinal > 0
                kept.append((index, segment))
            }
        } else {
            kept = resized.indices.map { ($0, resized[$0]) }
        }

        var copy = self
        copy.segments = kept.map(\.segment)
        let oldStarts = segmentStarts
        let newStarts = copy.segmentStarts
        copy.cues = cues.compactMap { cue in
            guard let old = oldStarts.lastIndex(where: { $0 <= cue.at }) else { return nil }
            guard let position = kept.firstIndex(where: { $0.original == old }) else { return nil }
            let offset = cue.at - oldStarts[old]
            guard offset < kept[position].segment.duration - 1 else { return nil }
            var moved = cue
            moved.at = newStarts[position] + offset
            return moved
        }
        return copy
    }

    /// A simple breathing practice: guided (arrive · breathe · settle) or quick (short intro, straight into breathing).
    public static func breathing(_ pattern: BreathPattern, name: String, cycles: Int, quick: Bool, soundscape: Soundscape = .ocean, symbol: String = "wind") -> PracticeSpec {
        let n = max(1, cycles)
        let guided = PracticeSpec(
            id: "breathe-\(pattern.notation)-\(n)\(quick ? "-quick" : "")",
            title: tr("\(name) Breathing", name),
            subtitle: tr("\(n) cycles · \(pattern.summary)", "\(n) Runden · \(pattern.summary)"),
            kind: .breathing,
            segments: [
                Segment(id: UUID(uuidString: "6D617269-6172-7269-7665-000000000001")!, kind: .speak, title: tr("Arrive", "Ankommen"), duration: 10, text: tr("Sit tall and soft. Follow the circle.", "Sitz aufrecht und weich. Folge dem Kreis.")),
                Segment(id: UUID(uuidString: "6D617269-6272-6561-7468-000000000002")!, kind: .breathe, title: name, duration: (Double(n) * pattern.cycleDuration * 10).rounded() / 10, caption: pattern.summary, breath: pattern),
                Segment(id: UUID(uuidString: "6D617269-7365-7474-6C65-000000000003")!, kind: .rest, title: tr("Settle", "Nachspüren"), duration: 10, text: tr("Let the breath return to its own rhythm.", "Lass den Atem zu seinem eigenen Rhythmus zurückfinden.")),
            ],
            style: .calm,
            soundscape: soundscape,
            palette: .ocean,
            symbol: symbol
        )
        return quick ? guided.applying(BreathingOptions(mode: .quick)) : guided
    }
}
