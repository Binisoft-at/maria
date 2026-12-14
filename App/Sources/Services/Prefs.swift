import Foundation
import MariaCore

/// UserDefaults keys (device-local settings). Content lives in SwiftData/iCloud.
enum Prefs {
    static let voiceProvider = "voice.provider"          // "elevenlabs" | "apple"
    static let primaryVoiceID = "voice.primary.id"
    static let primaryVoiceName = "voice.primary.name"
    static let alternateVoiceID = "voice.alternate.id"
    static let alternateVoiceName = "voice.alternate.name"
    static let voiceModel = "voice.model"
    static let appleVoiceID = "voice.apple.id"
    static let breathVoiceCycles = "voice.breathCueCycles"
    /// The voice says every inhale and exhale of a breathing segment (otherwise only the first `breathVoiceCycles`).
    static let breathVoiceAll = "voice.breathCueAll"
    static let defaultVoiceChoice = "voice.defaultChoice"

    static let ambientVolume = "sound.ambientVolume"
    static let voiceVolume = "sound.voiceVolume"
    static let bellVolume = "sound.bellVolume"
    static let mixWithOthers = "sound.mixWithOthers"
    static let breathChimes = "sound.breathChimes"

    static let moodCheckIn = "session.moodCheckIn"
    static let haptics = "session.haptics"
    static let countdown = "session.countdown"
    static let autoDim = "session.autoDim"
    static let captions = "session.captions"

    static let healthEnabled = "health.enabled"
    static let dailyGoalMinutes = "goal.dailyMinutes"
    static let appearance = "appearance"

    static let focusWorkMinutes = "focus.workMinutes"
    static let focusBlocks = "focus.blocks"
    static let focusShortID = "focus.shortID"
    static let focusLongID = "focus.longID"
    static let focusEndsAt = "focus.endsAt"
    static let focusBlockIndex = "focus.blockIndex"
    static let focusCompletedBlocks = "focus.completedBlocks"

    static let onboardingDone = "onboarding.done"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            voiceProvider: "elevenlabs",
            voiceModel: ElevenLabsModel.multilingualV2.rawValue,
            breathVoiceCycles: 3,
            breathVoiceAll: false,
            defaultVoiceChoice: "primary",
            ambientVolume: 0.45,
            voiceVolume: 1.0,
            bellVolume: 0.7,
            mixWithOthers: false,
            breathChimes: true,
            moodCheckIn: true,
            haptics: true,
            countdown: 3,
            autoDim: true,
            captions: true,
            healthEnabled: false,
            dailyGoalMinutes: 15,
            appearance: "system",
            focusWorkMinutes: 50,
            focusBlocks: 2,
            focusShortID: "ultra-rest-short",
            focusLongID: "ultra-rest-long",
        ])
    }

    static func double(_ key: String) -> Double { UserDefaults.standard.double(forKey: key) }
    static func bool(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
    static func int(_ key: String) -> Int { UserDefaults.standard.integer(forKey: key) }
    static func string(_ key: String) -> String { UserDefaults.standard.string(forKey: key) ?? "" }

    /// How many breaths of each breathing segment get a spoken cue (Int.max = every breath).
    static var breathCueCycles: Int { bool(breathVoiceAll) ? Int.max : max(0, int(breathVoiceCycles)) }
}

enum ElevenLabsModel: String, CaseIterable, Identifiable {
    case multilingualV2 = "eleven_multilingual_v2"
    case turboV25 = "eleven_turbo_v2_5"
    case flashV25 = "eleven_flash_v2_5"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .multilingualV2: return String(localized: "Multilingual v2 – richest")
        case .turboV25: return String(localized: "Turbo v2.5 – balanced")
        case .flashV25: return String(localized: "Flash v2.5 – cheapest")
        }
    }
}
