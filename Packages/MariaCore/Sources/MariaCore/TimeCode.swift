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
                guard let value = Double(part), value >= 0 else { return nil }
                values.append(value)
            }
            if values.count == 2 { return values[0] * 60 + values[1] }
            return values[0] * 3600 + values[1] * 60 + values[2]
        }

        // Unit style: "1h 10m 5s", "90s", "2 min", "1.5m", "45 sec"
        var total: Double = 0
        var number = ""
        var unit = ""
        var matchedAny = false
        func flush() -> Bool {
            guard !number.isEmpty else { return unit.isEmpty }
            guard let value = Double(number) else { return false }
            let u = unit.trimmed
            switch u {
            case "", "s", "sec", "secs", "second", "seconds": total += value
            case "m", "min", "mins", "minute", "minutes", "'": total += value * 60
            case "h", "hr", "hrs", "hour", "hours": total += value * 3600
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
        return matchedAny ? total : nil
    }

    /// "0:30", "16:00", "1:02:03".
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    /// Human friendly: "45 s", "8 min", "8 min 30 s", "1 h 10 min".
    public static func short(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "\(total) s" }
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        if s == 0 { return "\(m) min" }
        if m >= 10 { return "\(Int((Double(total) / 60).rounded())) min" }
        return "\(m) min \(s) s"
    }

    /// Rounded minutes for compact chips: "8 min", "<1 min".
    public static func minutes(_ seconds: TimeInterval) -> String {
        if seconds < 45 { return "<1 min" }
        return "\(Int((seconds / 60).rounded())) min"
    }
}
