import Foundation

/// The phone's voice setup. The watch receives it together with the generated ElevenLabs clips,
/// so it can play exactly the clips the phone would play for a practice.
public struct VoiceSetup: Codable, Hashable, Sendable {
    public enum Choice: String, Codable, Sendable {
        case primary
        case alternate
        case apple
    }

    public var primaryVoiceID: String
    public var alternateVoiceID: String
    public var modelID: String
    /// An ElevenLabs key exists and the provider isn't set to Apple.
    public var usesElevenLabs: Bool
    public var defaultChoice: Choice
    /// Apple voice chosen on the phone (used on the watch if it is installed there).
    public var appleVoiceID: String

    public init(primaryVoiceID: String = "", alternateVoiceID: String = "", modelID: String = "", usesElevenLabs: Bool = false, defaultChoice: Choice = .primary, appleVoiceID: String = "") {
        self.primaryVoiceID = primaryVoiceID
        self.alternateVoiceID = alternateVoiceID
        self.modelID = modelID
        self.usesElevenLabs = usesElevenLabs
        self.defaultChoice = defaultChoice
        self.appleVoiceID = appleVoiceID
    }

    /// A practice-level voice ("male", "female", "apple" or an ElevenLabs id) → choice + optional explicit id.
    public static func resolve(_ practiceVoice: String) -> (choice: Choice, explicitID: String?) {
        let trimmed = practiceVoice.trimmingCharacters(in: .whitespaces)
        switch trimmed.lowercased() {
        case "", "default", "male", "primary", "dallin": return (.primary, nil)
        case "female", "alternate", "second", "girl", "woman": return (.alternate, nil)
        case "apple", "system", "offline": return (.apple, nil)
        default: return (.primary, trimmed)
        }
    }

    /// ElevenLabs voice for a practice; nil when the Apple voice speaks.
    public func voiceID(forPracticeVoice practiceVoice: String) -> String? {
        guard usesElevenLabs else { return nil }
        let resolved = Self.resolve(practiceVoice)
        let choice = practiceVoice.isEmpty ? defaultChoice : resolved.choice
        if choice == .primary, let explicit = resolved.explicitID { return explicit }
        switch choice {
        case .primary: return primaryVoiceID.isEmpty ? nil : primaryVoiceID
        case .alternate: return alternateVoiceID.isEmpty ? (primaryVoiceID.isEmpty ? nil : primaryVoiceID) : alternateVoiceID
        case .apple: return nil
        }
    }

    /// File name of a cached clip (the same on phone and watch).
    public func clipFileName(for item: SpeechItem, voiceID: String) -> String {
        Fingerprint.voiceClip(text: item.text, voiceID: voiceID, modelID: modelID, style: item.style) + ".mp3"
    }

    /// Spoken breathing cues use a calm voice – a neutral one in motivational practices (same rule as the phone).
    public static func breathCue(_ phase: BreathPhase, practiceStyle: VoiceStyle) -> SpeechItem {
        SpeechItem(id: "breath-\(phase.rawValue)", text: phase.spokenCue, style: practiceStyle == .motivational ? .neutral : .calm)
    }
}
