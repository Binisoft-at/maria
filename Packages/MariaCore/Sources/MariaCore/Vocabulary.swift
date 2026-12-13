import Foundation

// MARK: - Practice kinds

/// What kind of practice something is. Drives default colours, symbols and grouping.
public enum PracticeKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case meditation
    case breathing
    case mindfulness
    case bodyScan = "body_scan"
    case prayer
    case breakProtocol = "break"
    case anchor
    case sleep
    case focus
    case movement
    case timer
    case visualization
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .meditation: return "Meditation"
        case .breathing: return "Breathing"
        case .mindfulness: return "Mindfulness"
        case .bodyScan: return "Body Scan"
        case .prayer: return "Prayer"
        case .breakProtocol: return "Break"
        case .anchor: return "Anchor"
        case .sleep: return "Sleep"
        case .focus: return "Focus"
        case .movement: return "Movement"
        case .timer: return "Timer"
        case .visualization: return "Visualization"
        case .custom: return "Custom"
        }
    }

    public var pluralTitle: String {
        switch self {
        case .meditation: return "Meditations"
        case .breathing: return "Breathwork"
        case .mindfulness: return "Mindfulness"
        case .bodyScan: return "Body Scans"
        case .prayer: return "Prayers"
        case .breakProtocol: return "Breaks"
        case .anchor: return "Anchors"
        case .sleep: return "Sleep"
        case .focus: return "Focus"
        case .movement: return "Movement"
        case .timer: return "Timers"
        case .visualization: return "Visualizations"
        case .custom: return "Custom"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .meditation: return "figure.mind.and.body"
        case .breathing: return "wind"
        case .mindfulness: return "leaf"
        case .bodyScan: return "figure.stand"
        case .prayer: return "hands.sparkles"
        case .breakProtocol: return "cup.and.saucer"
        case .anchor: return "lifepreserver"
        case .sleep: return "moon.stars"
        case .focus: return "scope"
        case .movement: return "figure.walk"
        case .timer: return "timer"
        case .visualization: return "eye"
        case .custom: return "sparkles"
        }
    }

    public var defaultPalette: Palette {
        switch self {
        case .meditation: return .dusk
        case .breathing: return .ocean
        case .mindfulness: return .sage
        case .bodyScan: return .lavender
        case .prayer: return .dawn
        case .breakProtocol: return .stillwater
        case .anchor: return .ember
        case .sleep: return .night
        case .focus: return .mist
        case .movement: return .forest
        case .timer: return .sand
        case .visualization: return .dawn
        case .custom: return .dusk
        }
    }

    public var defaultStyle: VoiceStyle {
        switch self {
        case .sleep, .bodyScan: return .sleepy
        case .prayer: return .prayerful
        case .movement, .focus: return .neutral
        case .breakProtocol, .meditation, .mindfulness, .timer: return .meditative
        case .breathing, .anchor, .visualization, .custom: return .calm
        }
    }

    /// Lenient parser for CSV input written by humans or AIs.
    public static func parse(_ raw: String) -> PracticeKind? {
        let key = raw.normalizedKey
        if key.isEmpty { return nil }
        if let exact = PracticeKind(rawValue: key) { return exact }
        switch key {
        case "meditate", "guided", "guided_meditation", "meditations": return .meditation
        case "breath", "breathe", "breathwork", "pranayama", "breathing_exercise": return .breathing
        case "mindful", "awareness", "presence": return .mindfulness
        case "bodyscan", "body", "scan", "body_scan_meditation": return .bodyScan
        case "prayers", "pray", "contemplation", "devotion": return .prayer
        case "break_protocol", "breaks", "pause", "rest", "ultra_rest", "ultrarest", "breakprotocol": return .breakProtocol
        case "situation", "situational", "anchors", "rescue", "sos", "remedy": return .anchor
        case "sleeping", "night", "bedtime", "wind_down": return .sleep
        case "concentration", "work", "deep_work": return .focus
        case "move", "workout", "stretch", "exercise", "walk", "yoga": return .movement
        case "unguided", "silent", "silence", "open": return .timer
        case "visualisation", "visualize", "visualise", "visualizations", "visualisations", "imagery",
             "guided_imagery", "mental_rehearsal", "rehearsal": return .visualization
        default: return nil
        }
    }
}

// MARK: - Segment kinds

/// A segment is one phase of a practice's timeline.
public enum SegmentKind: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Guided instruction: the text is spoken at the start, then the rest is quiet.
    case speak
    /// Paced breathing following `breath` for the whole segment.
    case breathe
    /// Silent rest (optional text spoken first).
    case rest
    /// A non-meditative activity such as a workout, a walk or journaling. Big countdown.
    case activity
    /// A prayer or reading. Spoken slowly and shown on screen.
    case prayer
    /// Unguided silent sitting with optional interval bells.
    case timer

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .speak: return "Guided"
        case .breathe: return "Breathe"
        case .rest: return "Rest"
        case .activity: return "Activity"
        case .prayer: return "Prayer"
        case .timer: return "Silent"
        }
    }

    public var symbol: String {
        switch self {
        case .speak: return "waveform"
        case .breathe: return "wind"
        case .rest: return "moon"
        case .activity: return "figure.run"
        case .prayer: return "book"
        case .timer: return "bell"
        }
    }

    public static func parse(_ raw: String) -> SegmentKind? {
        let key = raw.normalizedKey
        if key.isEmpty { return nil }
        if let exact = SegmentKind(rawValue: key) { return exact }
        switch key {
        case "guided", "instruction", "talk", "voice", "say", "narration", "intro", "outro", "release", "phase", "step": return .speak
        case "breath", "breathing", "pattern", "pranayama": return .breathe
        case "silence", "silent", "pause", "quiet", "nothing", "do_nothing", "stillness": return .rest
        case "workout", "exercise", "move", "movement", "walk", "stretch", "task", "journal", "write": return .activity
        case "reading", "read", "scripture", "psalm", "affirmation", "mantra": return .prayer
        case "unguided", "sit", "bells", "interval", "open": return .timer
        default: return nil
        }
    }
}

// MARK: - Voice style

/// How the voice speaks. Maps onto ElevenLabs voice settings and Apple speech rate.
public enum VoiceStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case meditative
    case calm
    case neutral
    case motivational
    case prayerful
    case sleepy

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .meditative: return tr("Meditative", "Meditativ")
        case .calm: return tr("Calm", "Ruhig")
        case .neutral: return tr("Neutral", "Neutral")
        case .motivational: return tr("Motivational", "Motivierend")
        case .prayerful: return tr("Prayerful", "Andächtig")
        case .sleepy: return tr("Sleepy", "Schläfrig")
        }
    }

    public var symbol: String {
        switch self {
        case .meditative: return "leaf"
        case .calm: return "water.waves"
        case .neutral: return "text.bubble"
        case .motivational: return "bolt.heart"
        case .prayerful: return "hands.sparkles"
        case .sleepy: return "moon.zzz"
        }
    }

    /// Approximate speaking pace used for timing estimates (English; German is slower, see AppLanguage.paceFactor).
    public var wordsPerMinute: Double {
        switch self {
        case .meditative: return 116
        case .calm: return 131
        case .neutral: return 150
        case .motivational: return 160
        case .prayerful: return 111
        case .sleepy: return 102
        }
    }

    /// Silence between sentences – slow styles leave room to arrive.
    public var sentenceGap: TimeInterval {
        switch self {
        case .meditative: return 0.7
        case .calm: return 0.4
        case .neutral: return 0.15
        case .motivational: return 0
        case .prayerful: return 0.8
        case .sleepy: return 1.0
        }
    }

    public var elevenLabsSettings: ElevenLabsVoiceSettings {
        switch self {
        case .meditative: return .init(stability: 0.75, similarityBoost: 0.8, style: 0.0, speed: 0.85)
        case .calm: return .init(stability: 0.6, similarityBoost: 0.8, style: 0.1, speed: 0.9)
        case .neutral: return .init(stability: 0.5, similarityBoost: 0.75, style: 0.0, speed: 1.0)
        case .motivational: return .init(stability: 0.35, similarityBoost: 0.8, style: 0.45, speed: 1.05)
        case .prayerful: return .init(stability: 0.7, similarityBoost: 0.8, style: 0.15, speed: 0.85)
        case .sleepy: return .init(stability: 0.85, similarityBoost: 0.8, style: 0.0, speed: 0.8)
        }
    }

    /// Relative to AVSpeechUtteranceDefaultSpeechRate (0.5).
    public var appleSpeechRate: Float {
        switch self {
        case .meditative: return 0.4
        case .calm: return 0.45
        case .neutral: return 0.5
        case .motivational: return 0.53
        case .prayerful: return 0.4
        case .sleepy: return 0.36
        }
    }

    public var applePitch: Float {
        switch self {
        case .meditative, .prayerful: return 0.95
        case .sleepy: return 0.9
        case .motivational: return 1.05
        case .calm, .neutral: return 1.0
        }
    }

    public static func parse(_ raw: String) -> VoiceStyle? {
        let key = raw.normalizedKey
        if key.isEmpty { return nil }
        if let exact = VoiceStyle(rawValue: key) { return exact }
        switch key {
        case "meditation", "meditational", "soft", "gentle", "slow": return .meditative
        case "soothing", "relaxed", "warm": return .calm
        case "normal", "plain", "default", "informative": return .neutral
        case "motivating", "energetic", "energizing", "uplifting", "coach", "pump", "powerful": return .motivational
        case "prayer", "reverent", "devotional", "spiritual": return .prayerful
        case "sleep", "whisper", "drowsy", "bedtime": return .sleepy
        default: return nil
        }
    }
}

public struct ElevenLabsVoiceSettings: Codable, Hashable, Sendable {
    public var stability: Double
    public var similarityBoost: Double
    public var style: Double
    public var speed: Double

    public init(stability: Double, similarityBoost: Double, style: Double, speed: Double) {
        self.stability = stability
        self.similarityBoost = similarityBoost
        self.style = style
        self.speed = speed
    }
}

// MARK: - Soundscapes

/// Procedurally generated ambience. No audio files, no licences, endless and seamless.
public enum Soundscape: String, Codable, CaseIterable, Sendable, Identifiable {
    case silence = "none"
    case rain
    case ocean
    case wind
    case night
    case drone
    case bowls
    case brownNoise = "brown_noise"
    case pinkNoise = "pink_noise"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .silence: return "Silence"
        case .rain: return "Soft Rain"
        case .ocean: return "Ocean"
        case .wind: return "Wind"
        case .night: return "Summer Night"
        case .drone: return "Warm Drone"
        case .bowls: return "Singing Bowls"
        case .brownNoise: return "Brown Noise"
        case .pinkNoise: return "Pink Noise"
        }
    }

    public var symbol: String {
        switch self {
        case .silence: return "speaker.slash"
        case .rain: return "cloud.rain"
        case .ocean: return "water.waves"
        case .wind: return "wind"
        case .night: return "moon.stars"
        case .drone: return "waveform"
        case .bowls: return "bell"
        case .brownNoise: return "waveform.path"
        case .pinkNoise: return "waveform.path.ecg"
        }
    }

    public static func parse(_ raw: String) -> Soundscape? {
        let key = raw.normalizedKey
        if key.isEmpty { return nil }
        if let exact = Soundscape(rawValue: key) { return exact }
        switch key {
        case "silence", "off", "no", "nothing", "quiet": return .silence
        case "rainfall", "soft_rain", "storm": return .rain
        case "sea", "waves", "beach", "water", "stream", "river": return .ocean
        case "breeze", "air": return .wind
        case "crickets", "summer_night", "nature", "forest", "evening": return .night
        case "music", "pad", "ambient", "drones", "background_music", "meditative_music", "om": return .drone
        case "bowl", "singing_bowls", "tibetan_bowls", "bells", "gong": return .bowls
        case "brown", "brownnoise", "deep_noise": return .brownNoise
        case "pink", "pinknoise", "noise", "white_noise", "white": return .pinkNoise
        default: return nil
        }
    }
}

// MARK: - Palettes

/// Colour moods for cards and the animated session backdrop. Hex values, platform-independent.
public enum Palette: String, Codable, CaseIterable, Sendable, Identifiable {
    case dawn
    case dusk
    case ocean
    case forest
    case sage
    case ember
    case night
    case mist
    case sand
    case lavender
    case stillwater

    public var id: String { rawValue }

    public var title: String { rawValue.capitalized }

    /// Three gradient stops from top to bottom.
    public var hexStops: [UInt32] {
        switch self {
        case .dawn: return [0xFFB38A, 0xF78CA2, 0x7A6FD6]
        case .dusk: return [0x2B2D6E, 0x6A4C93, 0xF4A6A0]
        case .ocean: return [0x0F4C75, 0x3282B8, 0x8FD3F4]
        case .forest: return [0x1B4332, 0x2D6A4F, 0x95D5B2]
        case .sage: return [0x3A5A40, 0x588157, 0xC9D6A3]
        case .ember: return [0x5B1A2E, 0xC8553D, 0xF6AE2D]
        case .night: return [0x0B1026, 0x1F2A5A, 0x4E5BA6]
        case .mist: return [0x52677A, 0x8FA3B5, 0xD9E2EA]
        case .sand: return [0x8C6A4F, 0xDDB892, 0xF2E8CF]
        case .lavender: return [0x5E4B8B, 0xB79CED, 0xE0C3FC]
        case .stillwater: return [0x1F4E4A, 0x2F6F68, 0xE8B08A]
        }
    }

    /// True when white text reads well on top of the palette.
    public var prefersLightText: Bool {
        switch self {
        case .mist, .sand, .lavender, .dawn: return false
        default: return true
        }
    }

    public static func parse(_ raw: String) -> Palette? {
        let key = raw.normalizedKey
        if key.isEmpty { return nil }
        if let exact = Palette(rawValue: key) { return exact }
        switch key {
        case "sunrise", "morning", "peach", "pink", "rose": return .dawn
        case "sunset", "evening", "purple", "violet": return .dusk
        case "blue", "sea", "water": return .ocean
        case "green", "trees", "woods": return .forest
        case "olive", "calm_green": return .sage
        case "fire", "red", "orange", "warm": return .ember
        case "dark", "midnight", "stars": return .night
        case "grey", "gray", "fog", "cloud": return .mist
        case "beige", "desert", "earth", "brown": return .sand
        case "lilac", "soft_purple": return .lavender
        case "teal", "ultra_rest", "rest", "still": return .stillwater
        default: return nil
        }
    }
}

// MARK: - Mood

public enum Mood: Int, Codable, CaseIterable, Sendable, Identifiable {
    case heavy = 1, low, okay, good, bright

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .heavy: return "Heavy"
        case .low: return "Low"
        case .okay: return "Okay"
        case .good: return "Good"
        case .bright: return "Bright"
        }
    }

    public var symbol: String {
        switch self {
        case .heavy: return "cloud.heavyrain"
        case .low: return "cloud"
        case .okay: return "cloud.sun"
        case .good: return "sun.min"
        case .bright: return "sun.max"
        }
    }
}

// MARK: - Log source

/// Where a journal entry came from. Lets you keep using other apps and still see everything in one place.
public enum LogSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case maria
    case watch
    case insightTimer = "insight_timer"
    case calm
    case breathingApp = "breathing_app"
    case freestyle
    case imported
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .maria: return "Maria"
        case .watch: return "Apple Watch"
        case .insightTimer: return "Insight Timer"
        case .calm: return "Calm"
        case .breathingApp: return "The Breathing App"
        case .freestyle: return "Freestyle"
        case .imported: return "Imported"
        case .other: return "Other"
        }
    }

    public var symbol: String {
        switch self {
        case .maria: return "sparkles"
        case .watch: return "applewatch"
        case .insightTimer: return "timer"
        case .calm: return "water.waves"
        case .breathingApp: return "wind"
        case .freestyle: return "figure.mind.and.body"
        case .imported: return "square.and.arrow.down"
        case .other: return "ellipsis.circle"
        }
    }

    public static func parse(_ raw: String) -> LogSource? {
        let key = raw.normalizedKey
        if key.isEmpty { return nil }
        if let exact = LogSource(rawValue: key) { return exact }
        switch key {
        case "insight", "insighttimer": return .insightTimer
        case "calm_app": return .calm
        case "breathing", "breathwrk", "breathe", "the_breathing_app": return .breathingApp
        case "free", "self", "own", "manual": return .freestyle
        case "apple_watch", "applewatch": return .watch
        case "app": return .maria
        default: return nil
        }
    }
}

// MARK: - Helpers

extension String {
    /// Lower-cased, trimmed, spaces and dashes folded into underscores.
    public var normalizedKey: String {
        let lowered = trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out = ""
        var lastWasSeparator = false
        for ch in lowered {
            if ch == " " || ch == "-" || ch == "_" || ch == "." || ch == "/" {
                if !lastWasSeparator && !out.isEmpty { out.append("_") }
                lastWasSeparator = true
            } else {
                out.append(ch)
                lastWasSeparator = false
            }
        }
        while out.hasSuffix("_") { out.removeLast() }
        return out
    }

    /// URL- and id-friendly slug, e.g. "Ultra-Rest · Short" → "ultra-rest-short".
    public var slug: String {
        var out = ""
        var lastDash = false
        for scalar in lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar), scalar.isASCII {
                out.unicodeScalars.append(scalar)
                lastDash = false
            } else if !lastDash && !out.isEmpty {
                out.append("-")
                lastDash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
