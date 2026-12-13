import Foundation

/// A piece of a spoken script: text, a deliberate pause, or words spoken on a steady beat.
public enum SpeechPiece: Hashable, Sendable {
    case text(String)
    case pause(TimeInterval)
    /// One word per beat: `[count 10]`, `[countdown 5]` or a written count like "one… two… three…".
    case beats([String], interval: TimeInterval)
}

/// One step of spoken guidance, as the voice plays it.
/// The step lasts at least `minimum` seconds (a beat or a pause); `gapAfter` seconds of silence follow it.
public struct SpeechStep: Hashable, Sendable {
    public var text: String?
    public var minimum: TimeInterval
    public var gapAfter: TimeInterval

    public init(text: String?, minimum: TimeInterval = 0, gapAfter: TimeInterval = 0) {
        self.text = text
        self.minimum = minimum
        self.gapAfter = gapAfter
    }
}

/// Script markup used in CSV `text` fields:
/// - `[pause 2s]`, `[pause 1.5]`, `[pause]` (= 1.5 s), `[breath]` (= 3 s), `...` is a natural short pause.
/// - `[count 10]` counts 1…10, one number per second; `[count 10 every 6s]` one number per 6 s;
///   `[countdown 5]` or `[count 5 to 1]` counts down. German works too: `[zählen 10 alle 6s]`.
/// - Three or more numbers in a row ("One… two… three…", "1, 2, 3") are spoken one per second.
/// - The voice speaks sentence by sentence; slow styles leave a short silence between sentences.
public enum SpeechScript {
    public static let defaultPause: TimeInterval = 1.5

    public static func pieces(_ text: String) -> [SpeechPiece] {
        var result: [SpeechPiece] = []
        var buffer = ""
        var index = text.startIndex

        func append(_ piece: SpeechPiece) {
            if case .pause(let added) = piece, case .pause(let existing)? = result.last {
                result[result.count - 1] = .pause(existing + added)
            } else {
                result.append(piece)
            }
        }

        func flushText() {
            let cleaned = buffer.trimmed
            if !cleaned.isEmpty { splitCounts(cleaned).forEach(append) }
            buffer = ""
        }

        while index < text.endIndex {
            let ch = text[index]
            if ch == "[", let close = text[index...].firstIndex(of: "]") {
                let inner = text[text.index(after: index)..<close].lowercased().trimmed
                if let marker = marker(inner) {
                    flushText()
                    append(marker)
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

    private static func marker(_ inner: String) -> SpeechPiece? {
        if let pause = pauseDuration(inner) { return .pause(pause) }
        return count(inner)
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

    /// `count 10`, `count 3 to 7`, `count 10 every 6s`, `countdown 5`, `zählen 10 alle 4s`.
    private static func count(_ inner: String) -> SpeechPiece? {
        let words = inner.replacingOccurrences(of: "–", with: " to ").replacingOccurrences(of: "-", with: " to ")
            .split(separator: " ").map(String.init)
        guard let head = words.first, ["count", "countdown", "zählen", "zähle", "countdown:"].contains(head) else { return nil }
        let down = head.hasPrefix("countdown")
        var numbers: [Int] = []
        var interval: TimeInterval = 1
        var i = 1
        while i < words.count {
            let word = words[i]
            if word == "every" || word == "alle" || word == "each", i + 1 < words.count {
                if let value = TimeCode.parse(words[i + 1]) { interval = value }
                i += 2
                continue
            }
            if let n = Int(word) { numbers.append(n) }
            i += 1
        }
        guard let first = numbers.first else { return nil }
        var from = 1, to = first
        if numbers.count >= 2 {
            from = first
            to = numbers[1]
        } else if down {
            from = first
            to = 1
        }
        let span = abs(to - from)
        guard span < 200 else { return nil }
        let step = to >= from ? 1 : -1
        let language = AppLanguage.current
        let spoken = stride(from: from, through: to, by: step).map { language.numberWord($0) }
        return .beats(spoken.map { $0.prefix(1).uppercased() + $0.dropFirst() }, interval: min(max(interval, 0.5), 60))
    }

    /// Splits written counts ("One… two… three…", "1, 2, 3, 4") out of running text.
    private static func splitCounts(_ text: String) -> [SpeechPiece] {
        let tokens = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        guard tokens.filter(NumberWords.isNumber).count >= 3 else { return [.text(text)] }
        var out: [SpeechPiece] = []
        var plain: [String] = []
        var i = 0
        while i < tokens.count {
            var j = i
            while j < tokens.count, NumberWords.isNumber(tokens[j]) { j += 1 }
            if j - i >= 3 {
                if !plain.isEmpty {
                    out.append(.text(plain.joined(separator: " ")))
                    plain = []
                }
                let words = tokens[i..<j].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.…;:!?-–—")) }
                out.append(.beats(words, interval: 1))
                i = j
            } else {
                plain.append(tokens[i])
                i += 1
            }
        }
        if !plain.isEmpty { out.append(.text(plain.joined(separator: " "))) }
        return out
    }

    /// Sentences of a text piece. A period after a single letter or a common abbreviation
    /// ("z. B.", "Dr.", "bzw.") doesn't end a sentence; "!" and "?" always do.
    public static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            current.append(ch)
            if ".!?".contains(ch) {
                // Include closing quotes/brackets right after the punctuation.
                var j = i + 1
                while j < chars.count, "\"'”“»«)".contains(chars[j]) {
                    current.append(chars[j])
                    j += 1
                }
                let nextIsSpace = j < chars.count && chars[j].isWhitespace
                if nextIsSpace && (ch != "." || !isAbbreviation(before: i, in: chars)) {
                    let s = current.trimmed
                    if !s.isEmpty { result.append(s) }
                    current = ""
                }
                i = j
                continue
            }
            i += 1
        }
        let rest = current.trimmed
        if !rest.isEmpty { result.append(rest) }
        return result
    }

    private static let abbreviations: Set<String> = [
        "dr", "mr", "mrs", "ms", "st", "vs", "etc", "eg", "ie", "ca", "bzw", "usw", "evtl", "ggf", "inkl", "bspw", "nr", "min", "sek", "std",
    ]

    private static func isAbbreviation(before index: Int, in chars: [Character]) -> Bool {
        var word = ""
        var k = index - 1
        while k >= 0, chars[k].isLetter || chars[k] == "." {
            if chars[k] != "." { word.insert(chars[k], at: word.startIndex) }
            k -= 1
        }
        return word.count == 1 || abbreviations.contains(word.lowercased())
    }

    /// The steps a voice plays for a text: sentence by sentence (with the style's pause between sentences),
    /// counts on their beat, pauses as silence.
    public static func steps(_ text: String, style: VoiceStyle) -> [SpeechStep] {
        var out: [SpeechStep] = []
        for piece in pieces(text) {
            switch piece {
            case .pause(let seconds):
                out.append(SpeechStep(text: nil, minimum: seconds))
            case .beats(let words, let interval):
                out += words.map { SpeechStep(text: $0, minimum: interval) }
            case .text(let t):
                let parts = style.sentenceGap > 0 ? sentences(t) : [t]
                for (i, sentence) in parts.enumerated() {
                    out.append(SpeechStep(text: sentence, gapAfter: i < parts.count - 1 ? style.sentenceGap : 0))
                }
            }
        }
        return out
    }

    /// The texts a voice needs clips for (unique, in order).
    public static func clipTexts(_ text: String, style: VoiceStyle) -> [String] {
        var seen = Set<String>()
        return steps(text, style: style).compactMap(\.text).filter { seen.insert($0).inserted }
    }

    /// Text without markup, for captions and Apple speech.
    public static func plainText(_ text: String) -> String {
        pieces(text).compactMap { piece -> String? in
            switch piece {
            case .text(let t): return t
            case .beats(let words, _): return words.joined(separator: ", ")
            case .pause: return nil
            }
        }.joined(separator: " ")
    }

    /// ElevenLabs understands `<break time="2.0s" />` (max 3 s per tag).
    public static func elevenLabsText(_ text: String) -> String {
        var out: [String] = []
        for piece in pieces(text) {
            switch piece {
            case .text(let t):
                out.append(t)
            case .beats(let words, _):
                out.append(words.joined(separator: "… "))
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

    private static func textWordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).filter { token in
            token.contains(where: { $0.isLetter || $0.isNumber })
        }.count
    }

    /// Rough spoken duration including pauses, beats and the pauses between sentences.
    public static func estimatedDuration(_ text: String, style: VoiceStyle, language: AppLanguage = .current) -> TimeInterval {
        var total: TimeInterval = 0
        let wordsPerMinute = style.wordsPerMinute * language.paceFactor
        for piece in pieces(text) {
            switch piece {
            case .pause(let s):
                total += s
            case .beats(let words, let interval):
                total += Double(words.count) * interval
            case .text(let t):
                total += Double(textWordCount(t)) * 60 / wordsPerMinute
                let normalized = t.replacingOccurrences(of: "...", with: "…")
                let sentenceBreaks = normalized.filter { ".!?".contains($0) }.count
                let ellipses = normalized.filter { $0 == "…" }.count
                total += Double(sentenceBreaks) * 0.35 + Double(ellipses) * 0.6
                if style.sentenceGap > 0 {
                    total += Double(max(0, sentences(t).count - 1)) * style.sentenceGap
                }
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
