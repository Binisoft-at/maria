import AVFoundation
import MariaCore

/// Picks natural-sounding Apple voices.
/// The system list also holds novelty voices (Albert, Bubbles, Zarvox …) and the robotic Eloquence voices
/// (Eddy, Flo, Grandma …). Sorting by name alone put one of those first – which is why the watch sounded odd.
enum SpeechVoices {
    static func isNatural(_ voice: AVSpeechSynthesisVoice) -> Bool {
        if voice.voiceTraits.contains(.isNoveltyVoice) || voice.voiceTraits.contains(.isPersonalVoice) { return false }
        let id = voice.identifier.lowercased()
        return !(id.contains("eloquence") || id.contains("speech.synthesis.voice") || id.contains("novelty"))
    }

    /// Natural voices in the app's language, best first: premium, enhanced, then the system's own default voice,
    /// Siri voices, the rest.
    static var ranked: [AVSpeechSynthesisVoice] { ranked(for: AppLanguage.current) }

    static func ranked(for language: AppLanguage) -> [AVSpeechSynthesisVoice] {
        let code = language.rawValue
        let home = language == .de ? "de-DE" : "en-US"
        let systemDefault = AVSpeechSynthesisVoice(language: home)?.identifier
        let all = AVSpeechSynthesisVoice.speechVoices().filter { isNatural($0) }
        let matching = all.filter { $0.language.lowercased().hasPrefix(code) }
        let pool = matching.isEmpty ? all.filter { $0.language.hasPrefix("en") } : matching
        func quality(_ v: AVSpeechSynthesisVoice) -> Int {
            switch v.quality {
            case .premium: return 0
            case .enhanced: return 1
            default: return 2
            }
        }
        func familiarity(_ v: AVSpeechSynthesisVoice) -> Int {
            if v.identifier == systemDefault { return 0 }
            if v.identifier.lowercased().contains("siri") { return 1 }
            return v.language == home ? 2 : 3
        }
        return pool.sorted { a, b in
            let ka = [quality(a), familiarity(a)]
            let kb = [quality(b), familiarity(b)]
            if ka != kb { return ka.lexicographicallyPrecedes(kb) }
            return a.name < b.name
        }
    }

    /// The voice to use: the chosen one if it exists on this device and speaks the app's language,
    /// otherwise the best natural voice for the language.
    static func best(preferring identifier: String? = nil) -> AVSpeechSynthesisVoice? {
        let language = AppLanguage.current
        if let identifier, !identifier.isEmpty, let chosen = AVSpeechSynthesisVoice(identifier: identifier), isNatural(chosen),
           chosen.language.lowercased().hasPrefix(language.rawValue) {
            return chosen
        }
        return ranked(for: language).first ?? AVSpeechSynthesisVoice(language: language == .de ? "de-DE" : "en-US")
    }
}
