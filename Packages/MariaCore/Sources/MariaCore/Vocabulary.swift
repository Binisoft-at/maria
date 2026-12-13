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
    /// A routine run (morning routine) – one session per run, for the journal and the daily streak.
    case routine
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .meditation: return tr("Meditation", "Meditation")
        case .breathing: return tr("Breathing", "Atmung")
        case .mindfulness: return tr("Mindfulness", "Achtsamkeit")
        case .bodyScan: return tr("Body Scan", "Body-Scan")
        case .prayer: return tr("Prayer", "Gebet")
        case .breakProtocol: return tr("Break", "Pause")
        case .anchor: return tr("Anchor", "Anker")
        case .sleep: return tr("Sleep", "Schlaf")
        case .focus: return tr("Focus", "Fokus")
        case .movement: return tr("Movement", "Bewegung")
        case .timer: return tr("Timer", "Timer")
        case .visualization: return tr("Visualization", "Visualisierung")
        case .routine: return tr("Routine", "Routine")
        case .custom: return tr("Custom", "Eigene Übung")
        }
    }

    public var pluralTitle: String {
        switch self {
        case .meditation: return tr("Meditations", "Meditationen")
        case .breathing: return tr("Breathwork", "Atemübungen")
        case .mindfulness: return tr("Mindfulness", "Achtsamkeit")
        case .bodyScan: return tr("Body Scans", "Body-Scans")
        case .prayer: return tr("Prayers", "Gebete")
        case .breakProtocol: return tr("Breaks", "Pausen")
        case .anchor: return tr("Anchors", "Anker")
        case .sleep: return tr("Sleep", "Schlaf")
        case .focus: return tr("Focus", "Fokus")
        case .movement: return tr("Movement", "Bewegung")
        case .timer: return tr("Timers", "Timer")
        case .visualization: return tr("Visualizations", "Visualisierungen")
        case .routine: return tr("Routines", "Routinen")
        case .custom: return tr("Custom", "Eigene Übungen")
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
        case .routine: return "sunrise"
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
        case .routine: return .ember
        case .custom: return .dusk
        }
    }

    public var defaultStyle: VoiceStyle {
        switch self {
        case .sleep, .bodyScan: return .sleepy
        case .prayer: return .prayerful
        case .movement, .focus: return .neutral
        case .routine: return .motivational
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
        case "meditate", "guided", "guided_meditation", "meditations",
             "meditationen", "meditieren", "geführte_meditation": return .meditation
        case "breath", "breathe", "breathwork", "pranayama", "breathing_exercise",
             "atmung", "atmen", "atem", "atemübung", "atemübungen", "atemarbeit": return .breathing
        case "mindful", "awareness", "presence", "achtsamkeit", "achtsam", "gewahrsein": return .mindfulness
        case "bodyscan", "body", "scan", "body_scan_meditation", "körper", "körperreise": return .bodyScan
        case "prayers", "pray", "contemplation", "devotion", "gebet", "gebete", "beten", "kontemplation", "andacht": return .prayer
        case "break_protocol", "breaks", "pause", "rest", "ultra_rest", "ultrarest", "breakprotocol",
             "pausen", "ruhepause", "erholung": return .breakProtocol
        case "situation", "situational", "anchors", "rescue", "sos", "remedy", "anker", "notfall", "soforthilfe": return .anchor
        case "sleeping", "night", "bedtime", "wind_down", "schlaf", "schlafen", "einschlafen", "nacht": return .sleep
        case "concentration", "work", "deep_work", "fokus", "konzentration", "arbeit": return .focus
        case "move", "workout", "stretch", "exercise", "walk", "yoga",
             "bewegung", "bewegen", "dehnen", "gehen": return .movement
        case "unguided", "silent", "silence", "open", "stille", "ungeführt": return .timer
        case "visualisation", "visualize", "visualise", "visualizations", "visualisations", "imagery",
             "guided_imagery", "mental_rehearsal", "rehearsal",
             "visualisierung", "visualisierungen", "visualisieren", "vorstellung", "imagination": return .visualization
        case "routines", "morning_routine", "morgenroutine", "routinen", "ritual": return .routine
        case "eigene", "eigene_übung", "eigenes", "benutzerdefiniert": return .custom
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
        case .speak: return tr("Guided", "Geführt")
        case .breathe: return tr("Breathe", "Atmen")
        case .rest: return tr("Rest", "Ruhe")
        case .activity: return tr("Activity", "Aktivität")
        case .prayer: return tr("Prayer", "Gebet")
        case .timer: return tr("Silent", "Stille")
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
        case "guided", "instruction", "talk", "voice", "say", "narration", "intro", "outro", "release", "phase", "step",
             "geführt", "sprechen", "anleitung", "einleitung", "ausklang", "stimme": return .speak
        case "breath", "breathing", "pattern", "pranayama", "atmen", "atmung", "atem", "atemmuster": return .breathe
        case "silence", "silent", "pause", "quiet", "nothing", "do_nothing", "stillness",
             "ruhe", "ruhen", "stille", "nichts_tun": return .rest
        case "workout", "exercise", "move", "movement", "walk", "stretch", "task", "journal", "write",
             "aktivität", "bewegung", "gehen", "dehnen", "aufgabe", "schreiben", "tagebuch": return .activity
        case "reading", "read", "scripture", "psalm", "affirmation", "mantra", "gebet", "lesung", "lesen", "bibel": return .prayer
        case "unguided", "sit", "bells", "interval", "open", "ungeführt", "sitzen", "glocken", "intervall": return .timer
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
        case "meditation", "meditational", "soft", "gentle", "slow", "meditativ", "sanft", "langsam": return .meditative
        case "soothing", "relaxed", "warm", "ruhig", "beruhigend", "entspannt": return .calm
        case "normal", "plain", "default", "informative", "sachlich", "standard": return .neutral
        case "motivating", "energetic", "energizing", "uplifting", "coach", "pump", "powerful",
             "motivierend", "energisch", "kraftvoll", "aufbauend": return .motivational
        case "prayer", "reverent", "devotional", "spiritual", "andächtig", "gebet", "spirituell": return .prayerful
        case "sleep", "whisper", "drowsy", "bedtime", "schläfrig", "schlaf", "flüsternd", "müde": return .sleepy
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
        case .silence: return tr("Silence", "Stille")
        case .rain: return tr("Soft Rain", "Sanfter Regen")
        case .ocean: return tr("Ocean", "Meer")
        case .wind: return tr("Wind", "Wind")
        case .night: return tr("Summer Night", "Sommernacht")
        case .drone: return tr("Warm Drone", "Warmer Klangteppich")
        case .bowls: return tr("Singing Bowls", "Klangschalen")
        case .brownNoise: return tr("Brown Noise", "Braunes Rauschen")
        case .pinkNoise: return tr("Pink Noise", "Rosa Rauschen")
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
        case "silence", "off", "no", "nothing", "quiet", "stille", "aus", "keine", "kein", "ohne": return .silence
        case "rainfall", "soft_rain", "storm", "regen", "sanfter_regen", "gewitter": return .rain
        case "sea", "waves", "beach", "water", "stream", "river", "meer", "ozean", "wellen", "strand", "wasser", "bach", "fluss": return .ocean
        case "breeze", "air", "brise", "luft": return .wind
        case "crickets", "summer_night", "nature", "forest", "evening", "grillen", "sommernacht", "natur", "wald", "abend": return .night
        case "music", "pad", "ambient", "drones", "background_music", "meditative_music", "om",
             "musik", "klangteppich", "klang", "hintergrundmusik": return .drone
        case "bowl", "singing_bowls", "tibetan_bowls", "bells", "gong", "klangschale", "klangschalen", "glocken": return .bowls
        case "brown", "brownnoise", "deep_noise", "braun", "braunes_rauschen": return .brownNoise
        case "pink", "pinknoise", "noise", "white_noise", "white", "rosa", "rosa_rauschen", "rauschen", "weißes_rauschen": return .pinkNoise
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

    public var title: String {
        switch self {
        case .dawn: return tr("Dawn", "Morgenrot")
        case .dusk: return tr("Dusk", "Dämmerung")
        case .ocean: return tr("Ocean", "Ozean")
        case .forest: return tr("Forest", "Wald")
        case .sage: return tr("Sage", "Salbei")
        case .ember: return tr("Ember", "Glut")
        case .night: return tr("Night", "Nacht")
        case .mist: return tr("Mist", "Nebel")
        case .sand: return tr("Sand", "Sand")
        case .lavender: return tr("Lavender", "Lavendel")
        case .stillwater: return tr("Stillwater", "Stilles Wasser")
        }
    }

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
        case "sunrise", "morning", "peach", "pink", "rose", "morgenrot", "sonnenaufgang", "morgen", "pfirsich", "rosa": return .dawn
        case "sunset", "evening", "purple", "violet", "dämmerung", "sonnenuntergang", "abend", "lila": return .dusk
        case "blue", "sea", "water", "ozean", "meer", "blau", "wasser": return .ocean
        case "green", "trees", "woods", "wald", "grün", "bäume": return .forest
        case "olive", "calm_green", "salbei", "oliv": return .sage
        case "fire", "red", "orange", "warm", "glut", "feuer", "rot": return .ember
        case "dark", "midnight", "stars", "nacht", "dunkel", "mitternacht", "sterne": return .night
        case "grey", "gray", "fog", "cloud", "nebel", "grau", "wolke": return .mist
        case "beige", "desert", "earth", "brown", "wüste", "erde", "braun": return .sand
        case "lilac", "soft_purple", "lavendel", "flieder": return .lavender
        case "teal", "ultra_rest", "rest", "still", "stilles_wasser", "türkis", "petrol": return .stillwater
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
        case .heavy: return tr("Heavy", "Schwer")
        case .low: return tr("Low", "Gedrückt")
        case .okay: return tr("Okay", "Okay")
        case .good: return tr("Good", "Gut")
        case .bright: return tr("Bright", "Strahlend")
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
        case .freestyle: return tr("Freestyle", "Frei geübt")
        case .imported: return tr("Imported", "Importiert")
        case .other: return tr("Other", "Andere")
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
        case "free", "self", "own", "manual", "frei", "frei_geübt", "selbst", "ohne_app": return .freestyle
        case "importiert", "import": return .imported
        case "andere", "anderes", "sonstige", "sonstiges": return .other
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
