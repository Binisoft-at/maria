import Foundation

/// A piece of a spoken script: text or a deliberate pause.
public enum SpeechPiece: Hashable, Sendable {
    case text(String)
    case pause(TimeInterval)
}

/// Script markup used in CSV `text` fields:
/// - `[pause 2s]`, `[pause 1.5]`, `[pause]` (= 1.5 s), `[breath]` (= 3 s), `...` is a natural short pause.
public enum SpeechScript {
    public static let defaultPause: TimeInterval = 1.5

    public static func pieces(_ text: String) -> [SpeechPiece] {
        var result: [SpeechPiece] = []
        var buffer = ""
        var index = text.startIndex

        func flushText() {
            let cleaned = buffer.trimmed
            if !cleaned.isEmpty { result.append(.text(cleaned)) }
            buffer = ""
        }

        while index < text.endIndex {
            let ch = text[index]
            if ch == "[", let close = text[index...].firstIndex(of: "]") {
                let inner = text[text.index(after: index)..<close].lowercased().trimmed
                if let pause = pauseDuration(inner) {
                    flushText()
                    if case .pause(let existing)? = result.last {
                        result[result.count - 1] = .pause(existing + pause)
                    } else {
                        result.append(.pause(pause))
                    }
                    index = text.index(after: close)
                    continue
                }
            }
            buffer.append(ch)
            index = text.index(after: index)
        }
        flushText()
        return result
    }

    private static func pauseDuration(_ inner: String) -> TimeInterval? {
        if inner == "pause" || inner == "break" { return defaultPause }
        if inner == "breath" || inner == "breathe" { return 3 }
        for prefix in ["pause", "break", "silence", "wait"] where inner.hasPrefix(prefix) {
            let rest = inner.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: " :=")).trimmed
            if rest.isEmpty { return defaultPause }
            if let value = TimeCode.parse(rest) { return min(max(value, 0.2), 60) }
        }
        return nil
    }

    /// Text without markup, for captions and Apple speech.
    public static func plainText(_ text: String) -> String {
        pieces(text).compactMap { piece -> String? in
            if case .text(let t) = piece { return t }
            return nil
        }.joined(separator: " ")
    }

    /// ElevenLabs understands `<break time="2.0s" />` (max 3 s per tag).
    public static func elevenLabsText(_ text: String) -> String {
        var out: [String] = []
        for piece in pieces(text) {
            switch piece {
            case .text(let t):
                out.append(t)
            case .pause(let seconds):
                var remaining = seconds
                while remaining > 0.05 {
                    let chunk = min(3.0, remaining)
                    out.append(String(format: "<break time=\"%.1fs\" />", chunk))
                    remaining -= chunk
                }
            }
        }
        return out.joined(separator: " ")
    }

    public static func wordCount(_ text: String) -> Int {
        plainText(text).split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).filter { token in
            token.contains(where: { $0.isLetter || $0.isNumber })
        }.count
    }

    /// Rough spoken duration including pauses and sentence breaks.
    public static func estimatedDuration(_ text: String, style: VoiceStyle) -> TimeInterval {
        var total: TimeInterval = 0
        for piece in pieces(text) {
            switch piece {
            case .pause(let s):
                total += s
            case .text(let t):
                let words = Double(wordCount(t))
                total += words * 60 / style.wordsPerMinute
                let normalized = t.replacingOccurrences(of: "...", with: "…")
                let sentenceBreaks = normalized.filter { ".!?".contains($0) }.count
                let ellipses = normalized.filter { $0 == "…" }.count
                total += Double(sentenceBreaks) * 0.35 + Double(ellipses) * 0.6
            }
        }
        return total
    }
}

/// Stable, platform-independent hash for cache keys (FNV-1a 64 bit). Not for security.
public enum Fingerprint {
    public static func hex(_ parts: String...) -> String {
        hex(parts)
    }

    public static func hex(_ parts: [String]) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x100000001b3
        for (i, part) in parts.enumerated() {
            if i > 0 {
                hash ^= 0x1f
                hash = hash &* prime
            }
            for byte in part.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* prime
            }
        }
        return String(format: "%016llx", hash)
    }

    /// Cache key for a synthesized voice clip.
    public static func voiceClip(text: String, voiceID: String, modelID: String, style: VoiceStyle) -> String {
        let s = style.elevenLabsSettings
        return hex(
            SpeechScript.elevenLabsText(text),
            voiceID,
            modelID,
            String(format: "%.2f|%.2f|%.2f|%.2f", s.stability, s.similarityBoost, s.style, s.speed)
        )
    }
}
