import Foundation

public enum BreathPhase: String, Codable, CaseIterable, Sendable {
    case inhale
    case topUp
    case holdIn
    case exhale
    case holdOut

    public var title: String {
        switch self {
        case .inhale: return tr("Inhale", "Einatmen")
        case .topUp: return tr("Sip in", "Nachatmen")
        case .holdIn: return tr("Hold", "Halten")
        case .exhale: return tr("Exhale", "Ausatmen")
        case .holdOut: return tr("Let go", "Loslassen")
        }
    }

    /// Very short spoken cue used for voice guidance of the first cycles.
    public var spokenCue: String {
        switch self {
        case .inhale: return tr("Inhale", "Einatmen")
        case .topUp: return tr("A little more", "Noch etwas ein")
        case .holdIn: return tr("Hold", "Halten")
        case .exhale: return tr("Exhale", "Ausatmen")
        case .holdOut: return tr("Let go", "Loslassen")
        }
    }
}

public struct BreathState: Equatable, Sendable {
    public var phase: BreathPhase
    /// 0…1 progress through the current phase.
    public var progress: Double
    public var remaining: Double
    public var cycle: Int
    /// 0.45…1.0 – size of the breathing orb.
    public var orbScale: Double
}

/// A breathing rhythm: inhale (+ optional top-up sip) · hold · exhale · hold.
/// Notation: "4-7-8" (in-hold-out), "4-4-4-4" (box), "5.5-5.5" (in-out), "2+1-0-6" (physiological sigh).
public struct BreathPattern: Codable, Hashable, Sendable {
    public var inhale: Double
    public var topUp: Double
    public var holdIn: Double
    public var exhale: Double
    public var holdOut: Double

    public init(inhale: Double, topUp: Double = 0, holdIn: Double = 0, exhale: Double, holdOut: Double = 0) {
        self.inhale = max(0, inhale)
        self.topUp = max(0, topUp)
        self.holdIn = max(0, holdIn)
        self.exhale = max(0, exhale)
        self.holdOut = max(0, holdOut)
    }

    public var cycleDuration: Double { inhale + topUp + holdIn + exhale + holdOut }

    public var breathsPerMinute: Double { cycleDuration > 0 ? 60 / cycleDuration : 0 }

    public var phases: [(phase: BreathPhase, duration: Double)] {
        var list: [(BreathPhase, Double)] = []
        if inhale > 0 { list.append((.inhale, inhale)) }
        if topUp > 0 { list.append((.topUp, topUp)) }
        if holdIn > 0 { list.append((.holdIn, holdIn)) }
        if exhale > 0 { list.append((.exhale, exhale)) }
        if holdOut > 0 { list.append((.holdOut, holdOut)) }
        return list.map { (phase: $0.0, duration: $0.1) }
    }

    /// Canonical notation, e.g. "4-7-8-0" or "2+1-0-6-0".
    public var notation: String {
        func n(_ v: Double) -> String {
            v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
        }
        let first = topUp > 0 ? "\(n(inhale))+\(n(topUp))" : n(inhale)
        return "\(first)-\(n(holdIn))-\(n(exhale))-\(n(holdOut))"
    }

    /// Short human description: "In 4 · Hold 7 · Out 8".
    public var summary: String {
        func n(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }
        var parts: [String] = []
        let inWord = tr("In", "Ein"), holdWord = tr("Hold", "Halten"), outWord = tr("Out", "Aus")
        parts.append(topUp > 0 ? "\(inWord) \(n(inhale))+\(n(topUp))" : "\(inWord) \(n(inhale))")
        if holdIn > 0 { parts.append("\(holdWord) \(n(holdIn))") }
        parts.append("\(outWord) \(n(exhale))")
        if holdOut > 0 { parts.append("\(holdWord) \(n(holdOut))") }
        return parts.joined(separator: " · ")
    }

    public var isValid: Bool { cycleDuration >= 1 && inhale > 0 && exhale > 0 && cycleDuration <= 120 }

    public init?(string raw: String) {
        let text = raw.trimmed.lowercased()
        guard !text.isEmpty else { return nil }

        // Word style: "in 4 hold 7 out 8 hold 0"
        if text.contains("in") || text.contains("out") {
            var inhale: Double?
            var hold1: Double = 0
            var exhale: Double?
            var hold2: Double = 0
            var pendingKey = ""
            let tokens = text.replacingOccurrences(of: ",", with: " ")
                .replacingOccurrences(of: "·", with: " ")
                .split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "/" })
                .map(String.init)
            for token in tokens {
                let cleaned = token.trimmingCharacters(in: CharacterSet(charactersIn: "s"))
                if let value = Double(cleaned) {
                    switch pendingKey {
                    case "in", "inhale": inhale = value
                    case "out", "exhale": exhale = value
                    case "hold":
                        if exhale == nil { hold1 = value } else { hold2 = value }
                    default: break
                    }
                    pendingKey = ""
                } else {
                    pendingKey = token
                }
            }
            guard let i = inhale, let e = exhale else { return nil }
            self.init(inhale: i, holdIn: hold1, exhale: e, holdOut: hold2)
            guard isValid else { return nil }
            return
        }

        let separators = CharacterSet(charactersIn: "-/:|,; x")
        let parts = text.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }

        var inhale: Double = 0
        var topUp: Double = 0
        let first = parts[0]
        if first.contains("+") {
            let sub = first.split(separator: "+").map { Double(String($0)) }
            guard sub.count == 2, let a = sub[0], let b = sub[1] else { return nil }
            inhale = a
            topUp = b
        } else {
            guard let a = Double(first) else { return nil }
            inhale = a
        }
        var rest: [Double] = []
        for part in parts.dropFirst() {
            guard let v = Double(part) else { return nil }
            rest.append(v)
        }
        switch rest.count {
        case 0: self.init(inhale: inhale, topUp: topUp, exhale: inhale)
        case 1: self.init(inhale: inhale, topUp: topUp, exhale: rest[0])
        case 2: self.init(inhale: inhale, topUp: topUp, holdIn: rest[0], exhale: rest[1])
        default: self.init(inhale: inhale, topUp: topUp, holdIn: rest[0], exhale: rest[1], holdOut: rest[2])
        }
        guard isValid else { return nil }
    }

    public func state(at time: Double) -> BreathState {
        let cycleLength = max(cycleDuration, 0.001)
        let t = max(0, time)
        let cycle = Int(t / cycleLength)
        var within = t - Double(cycle) * cycleLength
        let list = phases
        for (index, item) in list.enumerated() {
            if within < item.duration || index == list.count - 1 {
                let progress = item.duration > 0 ? min(1, within / item.duration) : 1
                return BreathState(
                    phase: item.phase,
                    progress: progress,
                    remaining: max(0, item.duration - within),
                    cycle: cycle,
                    orbScale: orbScale(for: item.phase, progress: progress)
                )
            }
            within -= item.duration
        }
        return BreathState(phase: .inhale, progress: 0, remaining: inhale, cycle: cycle, orbScale: BreathPattern.minScale)
    }

    public static let minScale = 0.45

    private func orbScale(for phase: BreathPhase, progress: Double) -> Double {
        let eased = 0.5 - 0.5 * cos(Double.pi * min(max(progress, 0), 1))
        let minS = BreathPattern.minScale
        let inhaleTop = topUp > 0 ? 0.9 : 1.0
        switch phase {
        case .inhale: return minS + (inhaleTop - minS) * eased
        case .topUp: return inhaleTop + (1.0 - inhaleTop) * eased
        case .holdIn: return 1.0
        case .exhale: return 1.0 - (1.0 - minS) * eased
        case .holdOut: return minS
        }
    }

    /// Number of whole cycles that fit into a duration.
    public func cycles(in duration: Double) -> Int {
        guard cycleDuration > 0 else { return 0 }
        return Int(duration / cycleDuration)
    }
}

public struct NamedBreathPattern: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var purpose: String
    public var pattern: BreathPattern
    public var symbol: String
}

extension BreathPattern {
    public static let box = BreathPattern(inhale: 4, holdIn: 4, exhale: 4, holdOut: 4)
    public static let relax478 = BreathPattern(inhale: 4, holdIn: 7, exhale: 8)
    public static let coherent = BreathPattern(inhale: 5.5, exhale: 5.5)
    public static let sigh = BreathPattern(inhale: 2, topUp: 1, exhale: 6)
    public static let longExhale = BreathPattern(inhale: 4, exhale: 6)
    public static let energize = BreathPattern(inhale: 4, exhale: 2)

    public static var presets: [NamedBreathPattern] { [
        NamedBreathPattern(id: "coherent", name: tr("Coherent", "Kohärentes Atmen"), purpose: tr("Balance · 5.5 breaths a minute", "Balance · 5,5 Atemzüge pro Minute"), pattern: .coherent, symbol: "heart.circle"),
        NamedBreathPattern(id: "box", name: tr("Box", "Box-Atmung"), purpose: tr("Steady focus under pressure", "Ruhiger Fokus unter Druck"), pattern: .box, symbol: "square"),
        NamedBreathPattern(id: "sigh", name: tr("Physiological Sigh", "Physiologischer Seufzer"), purpose: tr("Fastest way to calm down", "Am schnellsten ruhig werden"), pattern: .sigh, symbol: "wind"),
        NamedBreathPattern(id: "long-exhale", name: tr("Long Exhale", "Lange Ausatmung"), purpose: tr("Soothe the nervous system", "Beruhigt das Nervensystem"), pattern: .longExhale, symbol: "arrow.down.right.circle"),
        NamedBreathPattern(id: "478", name: tr("4-7-8", "4-7-8-Atmung"), purpose: tr("Wind down for sleep", "Runterkommen zum Schlafen"), pattern: .relax478, symbol: "moon.zzz"),
        NamedBreathPattern(id: "energize", name: tr("Energize", "Energie-Atmung"), purpose: tr("Wake up, gently", "Sanft wach werden"), pattern: .energize, symbol: "bolt"),
    ] }

    /// The preset with the same rhythm, if any.
    public var preset: NamedBreathPattern? {
        BreathPattern.presets.first { $0.pattern.notation == notation }
    }
}

/// The breathing someone uses most: the preset with the most sessions in the last 14 days
/// (ties: the one used most recently). Sessions from iPhone and watch count alike.
public enum BreathingFavorite {
    public struct Use: Sendable {
        public var pattern: BreathPattern
        public var date: Date

        public init(pattern: BreathPattern, date: Date) {
            self.pattern = pattern
            self.date = date
        }
    }

    public static func favorite(from uses: [Use], now: Date = Date(), days: Int = 14) -> NamedBreathPattern? {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        var counts: [String: (count: Int, last: Date)] = [:]
        for use in uses where use.date >= since && use.date <= now.addingTimeInterval(60) {
            guard let preset = use.pattern.preset else { continue }
            let entry = counts[preset.id] ?? (0, .distantPast)
            counts[preset.id] = (entry.count + 1, max(entry.last, use.date))
        }
        guard let best = counts.max(by: { a, b in
            a.value.count != b.value.count ? a.value.count < b.value.count : a.value.last < b.value.last
        }) else { return nil }
        return BreathPattern.presets.first { $0.id == best.key }
    }

    /// The rhythm of a breathing session, from the id it was logged with: "breathe-4-0-6-0-5-quick" (quick breathing)
    /// or a library practice's id (its first breathing segment).
    public static func pattern(forPracticeID id: String, library: [PracticeSpec]) -> BreathPattern? {
        if id.hasPrefix("breathe-") {
            let rest = String(id.dropFirst("breathe-".count))
            return BreathPattern.presets.map(\.pattern).first { rest.hasPrefix($0.notation + "-") }
        }
        guard let spec = library.first(where: { $0.id == id }) else { return nil }
        return spec.segments.first(where: { $0.kind == .breathe })?.breath
    }
}
