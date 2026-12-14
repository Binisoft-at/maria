import Foundation

/// Parsing and formatting of time codes such as "0:30", "2:30", "1:02:03", "90s", "1.5m", "2 min".
public enum TimeCode {
    public static func parse(_ raw: String) -> TimeInterval? {
        var text = raw.trimmed.lowercased()
        if text.isEmpty { return nil }
        text = text.replacingOccurrences(of: ",", with: ".")

        // Clock style: h:mm:ss or m:ss
        if text.contains(":") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { String($0).trimmed }
            guard parts.count >= 2, parts.count <= 3 else { return nil }
            var values: [Double] = []
            for part in parts {
                guard let value = Double(part), value.isFinite, value >= 0 else { return nil }
                values.append(value)
            }
            let total = values.count == 2 ? values[0] * 60 + values[1] : values[0] * 3600 + values[1] * 60 + values[2]
            return total.isFinite ? total : nil
        }

        // Unit style: "1h 10m 5s", "90s", "2 min", "1.5m", "45 sec", "8 Min. 15 Sek."
        // A period right after a letter marks an abbreviation ("Min."), not a decimal point.
        var withoutAbbreviationDots = ""
        for ch in text where !(ch == "." && (withoutAbbreviationDots.last?.isLetter ?? false)) {
            withoutAbbreviationDots.append(ch)
        }
        text = withoutAbbreviationDots
        var total: Double = 0
        var number = ""
        var unit = ""
        var matchedAny = false
        func flush() -> Bool {
            guard !number.isEmpty else { return unit.isEmpty }
            // "inf" or 400 digits would give an endless segment (and crash the clock text).
            guard let value = Double(number), value.isFinite else { return false }
            let u = unit.trimmed
            switch u {
            case "", "s", "sec", "secs", "second", "seconds", "sek", "sekunde", "sekunden": total += value
            case "m", "min", "mins", "minute", "minutes", "'", "minuten": total += value * 60
            case "h", "hr", "hrs", "hour", "hours", "std", "stunde", "stunden": total += value * 3600
            default: return false
            }
            matchedAny = true
            number = ""
            unit = ""
            return true
        }
        for ch in text {
            if ch.isNumber || ch == "." {
                if !unit.trimmed.isEmpty {
                    if !flush() { return nil }
                }
                unit = ""
                number.append(ch)
            } else if ch == " " {
                if !number.isEmpty && !unit.isEmpty { if !flush() { return nil } }
                else if !unit.isEmpty { unit.append(ch) }
            } else {
                unit.append(ch)
            }
        }
        if !flush() { return nil }
        return matchedAny && total.isFinite ? total : nil
    }

    /// Upper bound for displayed durations (about 31 years): `Int` is 32 bits on the watch (arm64_32).
    static let displayLimit: TimeInterval = 1_000_000_000

    /// Whole seconds for display; never traps on NaN, infinity or absurdly large values.
    static func wholeSeconds(_ seconds: TimeInterval) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int(min(seconds, displayLimit).rounded())
    }

    /// "0:30", "16:00", "1:02:03".
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = wholeSeconds(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    /// Human friendly: "45 s", "8 min", "8 min 30 s", "1 h 10 min" (German: "45 Sek.", "8 Min. 30 Sek.", "1 Std. 10 Min.").
    public static func short(_ seconds: TimeInterval) -> String {
        let total = wholeSeconds(seconds)
        let secUnit = tr("s", "Sek."), minUnit = tr("min", "Min."), hourUnit = tr("h", "Std.")
        if total < 60 { return "\(total) \(secUnit)" }
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return m > 0 ? "\(h) \(hourUnit) \(m) \(minUnit)" : "\(h) \(hourUnit)" }
        if s == 0 { return "\(m) \(minUnit)" }
        if m >= 10 { return "\(Int((Double(total) / 60).rounded())) \(minUnit)" }
        return "\(m) \(minUnit) \(s) \(secUnit)"
    }

    /// Rounded minutes for compact chips: "8 min", "<1 min" (German: "8 Min.").
    public static func minutes(_ seconds: TimeInterval) -> String {
        let minUnit = tr("min", "Min.")
        let value = seconds.isFinite ? min(seconds, displayLimit) : 0
        if value < 45 { return "<1 \(minUnit)" }
        return "\(Int((value / 60).rounded())) \(minUnit)"
    }
}
