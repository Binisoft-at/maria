import Foundation

// A routine: steps you go through one after another, on the iPhone or Apple Watch – the morning routine first.
// Stored as JSON (iPhone and Mac: iCloud key-value store; the watch gets it from the iPhone), never in the CloudKit schema.
// Every field decodes with a default, so older and newer app versions read each other's routines.

/// How a step runs.
public enum RoutineStepKind: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Start, then tick off (water, brushing teeth).
    case check
    /// Counts down to a target, speaks the time, can end itself (cold shower).
    case timer
    /// A target to beat: counts on past it with fire (plank).
    case challenge
    /// Wim Hof breathing: rounds of fast deep breaths, holding, recovery breath.
    case breathing
    /// Prayer texts: read aloud, shown as text or only marked by a sound.
    case prayer
    /// Own recordings and affirmations over music (incantations).
    case audio

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .check: return tr("Check off", "Abhaken")
        case .timer: return tr("Timer", "Timer")
        case .challenge: return tr("Challenge", "Challenge")
        case .breathing: return tr("Wim Hof breathing", "Wim-Hof-Atmung")
        case .prayer: return tr("Prayer", "Gebet")
        case .audio: return tr("Audio & affirmations", "Audio & Affirmationen")
        }
    }

    public var symbol: String {
        switch self {
        case .check: return "checkmark.circle"
        case .timer: return "timer"
        case .challenge: return "flame"
        case .breathing: return "wind"
        case .prayer: return "hands.sparkles"
        case .audio: return "waveform"
        }
    }

    public var hint: String {
        switch self {
        case .check: return tr("Start, then tick it off – Maria keeps the time.", "Starten, dann abhaken – Maria misst die Zeit.")
        case .timer: return tr("Counts down and speaks the time, e.g. every 30 seconds.", "Zählt herunter und sagt die Zeit an, z. B. alle 30 Sekunden.")
        case .challenge: return tr("A target to beat – the clock keeps running past it, with fire.", "Ein Ziel zum Knacken – die Uhr läuft darüber hinaus weiter, mit Feuer.")
        case .breathing: return tr("Rounds of deep breaths, then a hold and a recovery breath. Sit or lie down – never in water, never while driving. If you feel dizzy, stop and breathe normally.",
                                  "Runden tiefer Atemzüge, dann Luft anhalten und Erholungsatemzug. Im Sitzen oder Liegen – nie im Wasser, nie am Steuer. Bei Schwindel aufhören und normal atmen.")
        case .prayer: return tr("Read aloud, as text only, or just a sound when the position changes.", "Vorgelesen, nur als Text oder nur ein Klang, wenn die Position wechselt.")
        case .audio: return tr("Your recordings, or affirmations spoken over music.", "Deine Aufnahmen oder Affirmationen, gesprochen über Musik.")
        }
    }
}

/// What a step does for body and mind – picks the research-based facts after the routine.
public enum RoutineEffect: String, Codable, CaseIterable, Sendable, Identifiable {
    case water
    case cold
    case teeth
    case plank
    case wimHof = "wim_hof"
    case prayer
    case affirmation
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .water: return tr("Drinking water", "Wasser trinken")
        case .cold: return tr("Cold", "Kälte")
        case .teeth: return tr("Brushing teeth", "Zähne putzen")
        case .plank: return tr("Holding (plank)", "Halten (Plank)")
        case .wimHof: return tr("Wim Hof breathing", "Wim-Hof-Atmung")
        case .prayer: return tr("Prayer", "Gebet")
        case .affirmation: return tr("Affirmations", "Affirmationen")
        case .other: return tr("Other", "Sonstiges")
        }
    }

    /// Typical length when a step has no timer.
    var typicalSeconds: Double {
        switch self {
        case .water: return 60
        case .teeth: return 120
        default: return 120
        }
    }
}

/// Music under a step on the iPhone/Mac: one of Maria's soundscapes or an audio file you added.
public struct RoutineMusic: Codable, Hashable, Sendable {
    public enum Source: String, Codable, CaseIterable, Sendable {
        case none
        case soundscape
        case file
        /// A playlist or song from the Music app (iPhone): `value` is "playlist:<id>" or "song:<id>", `title` its name.
        case library
    }

    public var source: Source
    /// The soundscape's raw value, the file name in the routine audio folder or the Music app item ("playlist:<id>").
    public var value: String
    public var title: String
    /// 0 … 1.
    public var volume: Double

    public init(source: Source = .none, value: String = "", title: String = "", volume: Double = 0.5) {
        self.source = source
        self.value = value
        self.title = title
        self.volume = volume
    }

    public static let none = RoutineMusic()

    public var isOn: Bool { source != .none && !value.isEmpty }
    public var soundscape: Soundscape? { source == .soundscape ? Soundscape(rawValue: value) : nil }

    public var displayTitle: String {
        switch source {
        case .none: return tr("No music", "Keine Musik")
        case .soundscape: return soundscape?.title ?? title
        case .file: return title.isEmpty ? value : title
        case .library: return title.isEmpty ? tr("Music app", "Musik-App") : title
        }
    }

    /// What kind of Music app item.
    public enum LibraryKind: String, Sendable {
        case playlist
        case song
    }

    /// A playlist or song from the Music app.
    public static func library(_ kind: LibraryKind, id: UInt64, title: String) -> RoutineMusic {
        RoutineMusic(source: .library, value: "\(kind.rawValue):\(id)", title: title, volume: 1)
    }

    /// The Music app item, when the source is `.library`.
    public var libraryItem: (kind: LibraryKind, id: UInt64)? {
        guard source == .library else { return nil }
        let pieces = value.split(separator: ":", maxSplits: 1).map(String.init)
        guard pieces.count == 2, let kind = LibraryKind(rawValue: pieces[0]), let id = UInt64(pieces[1]) else { return nil }
        return (kind, id)
    }

    /// Music the app plays itself – its volume can be set. The Music app plays at the system volume.
    public var hasOwnVolume: Bool { source == .soundscape || source == .file }

    enum CodingKeys: String, CodingKey { case source, value, title, volume }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = c.routineValue(.source, default: .none)
        value = c.routineValue(.value, default: "")
        title = c.routineValue(.title, default: "")
        volume = c.routineValue(.volume, default: 0.5)
    }
}

/// Wim Hof breathing: `rounds` × `breaths` deep breaths at a pace, then hold and a recovery breath.
public struct WimHofOptions: Codable, Hashable, Sendable {
    public var rounds: Int
    public var breaths: Int
    /// One breath in and out, in seconds – the pace (smaller = faster).
    public var secondsPerBreath: Double
    /// After the last breath: breathe out and hold until you tap.
    public var retention: Bool
    /// Recovery breath: breathe in fully and hold this long.
    public var recoveryHold: Double

    public init(rounds: Int = 3, breaths: Int = 30, secondsPerBreath: Double = 3, retention: Bool = true, recoveryHold: Double = 15) {
        self.rounds = rounds
        self.breaths = breaths
        self.secondsPerBreath = secondsPerBreath
        self.retention = retention
        self.recoveryHold = recoveryHold
    }

    /// Paces offered in the settings, fast to slow.
    public static let paces: [Double] = [2, 2.5, 3, 3.5, 4, 5]

    public static func paceTitle(_ seconds: Double) -> String {
        let perMinute = Int((60 / max(0.5, seconds)).rounded())
        return tr("\(perMinute) breaths/min", "\(perMinute) Atemzüge/Min.")
    }

    enum CodingKeys: String, CodingKey { case rounds, breaths, secondsPerBreath, retention, recoveryHold }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WimHofOptions()
        rounds = c.routineValue(.rounds, default: d.rounds)
        breaths = c.routineValue(.breaths, default: d.breaths)
        secondsPerBreath = c.routineValue(.secondsPerBreath, default: d.secondsPerBreath)
        retention = c.routineValue(.retention, default: d.retention)
        recoveryHold = c.routineValue(.recoveryHold, default: d.recoveryHold)
    }
}

/// How a prayer runs.
public enum PrayerMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Every part you haven't learned yet is read aloud; learned parts are marked by a sound.
    case audio
    /// The text on screen, you go on with a tap.
    case text
    /// Only a sound when the next part (or position) starts.
    case sounds

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .audio: return tr("Read aloud", "Vorlesen")
        case .text: return tr("Text only", "Nur Text")
        case .sounds: return tr("Sounds only", "Nur Klänge")
        }
    }

    public var symbol: String {
        switch self {
        case .audio: return "speaker.wave.2"
        case .text: return "text.alignleft"
        case .sounds: return "bell"
        }
    }
}

/// One part of a prayer – a text, the position you take for it and how long it takes.
public struct PrayerPart: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var text: String
    /// "Standing", "Bowing", … – shown and announced by a sound when it changes.
    public var posture: String
    /// How long the part takes (estimated from the text, adjustable).
    public var seconds: Double
    /// false once you know it by heart: then only the sound marks it, in every mode.
    public var spoken: Bool
    /// The words are said this often ("3×").
    public var repeats: Int

    public init(id: String = UUID().uuidString, title: String = "", text: String = "", posture: String = "", seconds: Double? = nil, spoken: Bool = true, repeats: Int = 1) {
        self.id = id
        self.title = title
        self.text = text
        self.posture = posture
        self.repeats = max(1, repeats)
        self.seconds = seconds ?? PrayerText.estimatedSeconds(text, repeats: repeats)
        self.spoken = spoken
    }

    /// You gave the part more time than reading it takes (e.g. "Preparation (30 s)"): after reading, Maria waits
    /// until that time is up.
    public var hasOwnTime: Bool {
        seconds > PrayerText.estimatedSeconds(text, repeats: repeats) + 1
    }

    /// What Maria reads: the text, as often as it is said.
    public var spokenText: String {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard repeats > 1, !body.isEmpty else { return body }
        return Array(repeating: body, count: repeats).joined(separator: "\n\n")
    }

    enum CodingKeys: String, CodingKey { case id, title, text, posture, seconds, spoken, repeats }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.routineValue(.id, default: UUID().uuidString)
        title = c.routineValue(.title, default: "")
        let body: String = c.routineValue(.text, default: "")
        text = body
        posture = c.routineValue(.posture, default: "")
        let stored: Int = c.routineValue(.repeats, default: 1)
        let times = max(1, stored)
        repeats = times
        seconds = c.routineValue(.seconds, default: PrayerText.estimatedSeconds(body, repeats: times))
        spoken = c.routineValue(.spoken, default: true)
    }
}

public struct PrayerOptions: Codable, Hashable, Sendable {
    public var mode: PrayerMode
    public var parts: [PrayerPart]
    /// The id of a prayer from your prayer list this step uses (its text, mode and what you know by heart);
    /// empty = the step's own parts.
    public var source: String

    public init(mode: PrayerMode = .audio, parts: [PrayerPart] = [], source: String = "") {
        self.mode = mode
        self.parts = parts
        self.source = source
    }

    public var totalSeconds: Double { parts.reduce(0) { $0 + $1.seconds } }

    public var isLinked: Bool { !source.isEmpty }

    enum CodingKeys: String, CodingKey { case mode, parts, source }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = c.routineValue(.mode, default: .audio)
        parts = c.routineValue(.parts, default: [])
        source = c.routineValue(.source, default: "")
    }
}

/// An audio file you added (incantations, music) – lives on the device in the routine audio folder.
public struct RoutineAudioFile: Codable, Hashable, Sendable, Identifiable {
    /// The file name in the routine audio folder.
    public var id: String
    public var title: String
    public var seconds: Double

    public init(id: String, title: String, seconds: Double) {
        self.id = id
        self.title = title
        self.seconds = seconds
    }

    enum CodingKeys: String, CodingKey { case id, title, seconds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.routineValue(.id, default: "")
        title = c.routineValue(.title, default: "")
        seconds = c.routineValue(.seconds, default: 0)
    }
}

/// Incantations: your recordings in order, and/or affirmations (one per line) spoken over music.
public struct AffirmationOptions: Codable, Hashable, Sendable {
    public var files: [RoutineAudioFile]
    /// One affirmation per line.
    public var text: String
    /// How often the affirmations are spoken.
    public var repeats: Int
    /// 0 … 1 – the voice against the music.
    public var voiceVolume: Double
    /// Seconds of silence after each affirmation – time to say it yourself.
    public var gap: Double

    public init(files: [RoutineAudioFile] = [], text: String = "", repeats: Int = 1, voiceVolume: Double = 1, gap: Double = 2) {
        self.files = files
        self.text = text
        self.repeats = repeats
        self.voiceVolume = voiceVolume
        self.gap = gap
    }

    /// The affirmations, one per non-empty line.
    public var lines: [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public var isEmpty: Bool { files.isEmpty && lines.isEmpty }

    public var estimatedSeconds: Double {
        let spoken = lines.reduce(0.0) { $0 + PrayerText.estimatedSeconds($1) + gap } * Double(max(1, repeats))
        return files.reduce(0) { $0 + $1.seconds } + spoken
    }

    enum CodingKeys: String, CodingKey { case files, text, repeats, voiceVolume, gap }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        files = c.routineValue(.files, default: [])
        text = c.routineValue(.text, default: "")
        repeats = c.routineValue(.repeats, default: 1)
        voiceVolume = c.routineValue(.voiceVolume, default: 1)
        gap = c.routineValue(.gap, default: 2)
    }
}

/// One step of a routine. Every step carries all options; its `kind` decides which ones count.
public struct RoutineStep: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: RoutineStepKind
    public var effect: RoutineEffect
    /// Empty = the built-in name for the step's id, in the app's language.
    public var title: String
    public var symbol: String
    /// A short line under the title.
    public var note: String
    public var isEnabled: Bool
    /// Timer and challenge: the target in seconds.
    public var seconds: Int
    /// Timer: quick choices offered before it starts (e.g. 1 and 2 minutes).
    public var quickSeconds: [Int]
    /// Speak the time every … seconds (0 = silent).
    public var cueEvery: Int
    /// Timer: ends itself at the target – handy with wet hands or the watch's water lock.
    public var autoFinish: Bool
    /// Apple Watch: turns on the water lock while the timer runs.
    public var waterLock: Bool
    /// iPhone/Mac: music under the step.
    public var music: RoutineMusic
    public var breathing: WimHofOptions
    public var prayer: PrayerOptions
    public var affirmations: AffirmationOptions

    public init(id: String = UUID().uuidString, kind: RoutineStepKind, effect: RoutineEffect = .other, title: String = "", symbol: String? = nil, note: String = "", isEnabled: Bool = true, seconds: Int = 120, quickSeconds: [Int] = [], cueEvery: Int = 30, autoFinish: Bool = false, waterLock: Bool = false, music: RoutineMusic = .none, breathing: WimHofOptions = WimHofOptions(), prayer: PrayerOptions = PrayerOptions(), affirmations: AffirmationOptions = AffirmationOptions()) {
        self.id = id
        self.kind = kind
        self.effect = effect
        self.title = title
        self.symbol = symbol ?? kind.symbol
        self.note = note
        self.isEnabled = isEnabled
        self.seconds = seconds
        self.quickSeconds = quickSeconds
        self.cueEvery = cueEvery
        self.autoFinish = autoFinish
        self.waterLock = waterLock
        self.music = music
        self.breathing = breathing
        self.prayer = prayer
        self.affirmations = affirmations
    }

    public var displayTitle: String {
        let own = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? (RoutineStep.builtInTitle(id) ?? kind.title) : own
    }

    /// Names of the built-in steps, so they follow the app's language until you rename them.
    public static func builtInTitle(_ id: String) -> String? {
        switch id {
        case "water": return tr("Water", "Wasser")
        case "cold-shower": return tr("Cold shower", "Kalt duschen")
        case "teeth": return tr("Brush teeth", "Zähne putzen")
        case "plank": return tr("Plank", "Plank")
        case "breathing": return tr("Breathing", "Atmung")
        case "prayer": return tr("Prayer", "Gebet")
        case "incantations": return tr("Morning incantations", "Morgen-Incantations")
        default: return nil
        }
    }

    /// The step has a clock that counts down to a target.
    public var hasTarget: Bool { kind == .timer || kind == .challenge }

    /// Nothing to play yet (a prayer without text, incantations without audio or lines) – it is simply ticked off.
    public var isEmpty: Bool {
        switch kind {
        case .prayer: return prayer.parts.isEmpty
        case .audio: return affirmations.isEmpty && !music.isOn
        default: return false
        }
    }

    /// Rough length for the overview.
    public var estimatedSeconds: Double {
        switch kind {
        case .check: return effect.typicalSeconds
        case .timer, .challenge: return Double(seconds)
        case .breathing: return WimHofPlan(breathing).estimatedSeconds
        case .prayer: return prayer.parts.isEmpty ? 300 : prayer.totalSeconds
        case .audio: return affirmations.isEmpty ? 180 : affirmations.estimatedSeconds
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, effect, title, symbol, note, isEnabled, seconds, quickSeconds, cueEvery, autoFinish, waterLock, music, breathing, prayer, affirmations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.routineValue(.id, default: UUID().uuidString)
        let stepKind: RoutineStepKind = c.routineValue(.kind, default: .check)
        kind = stepKind
        effect = c.routineValue(.effect, default: .other)
        title = c.routineValue(.title, default: "")
        symbol = c.routineValue(.symbol, default: stepKind.symbol)
        note = c.routineValue(.note, default: "")
        isEnabled = c.routineValue(.isEnabled, default: true)
        seconds = c.routineValue(.seconds, default: 120)
        quickSeconds = c.routineValue(.quickSeconds, default: [])
        cueEvery = c.routineValue(.cueEvery, default: 30)
        autoFinish = c.routineValue(.autoFinish, default: false)
        waterLock = c.routineValue(.waterLock, default: false)
        music = c.routineValue(.music, default: .none)
        breathing = c.routineValue(.breathing, default: WimHofOptions())
        prayer = c.routineValue(.prayer, default: PrayerOptions())
        affirmations = c.routineValue(.affirmations, default: AffirmationOptions())
    }
}

/// A notification that invites you to start the routine.
public struct RoutineReminder: Codable, Hashable, Sendable {
    public var isEnabled: Bool
    public var hour: Int
    public var minute: Int
    /// 1 = Sunday … 7 = Saturday (Calendar weekdays); empty = every day.
    public var weekdays: [Int]

    public init(isEnabled: Bool = false, hour: Int = 6, minute: Int = 30, weekdays: [Int] = []) {
        self.isEnabled = isEnabled
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
    }

    enum CodingKeys: String, CodingKey { case isEnabled, hour, minute, weekdays }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = c.routineValue(.isEnabled, default: false)
        hour = c.routineValue(.hour, default: 6)
        minute = c.routineValue(.minute, default: 30)
        weekdays = c.routineValue(.weekdays, default: [])
    }
}

public struct Routine: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    /// Empty = "Morning routine" in the app's language.
    public var title: String
    public var steps: [RoutineStep]
    public var reminder: RoutineReminder
    /// Spoken guidance (titles, time, breathing cues).
    public var voice: Bool

    public init(id: String = Routine.morningID, title: String = "", steps: [RoutineStep], reminder: RoutineReminder = RoutineReminder(), voice: Bool = true) {
        self.id = id
        self.title = title
        self.steps = steps
        self.reminder = reminder
        self.voice = voice
    }

    public static let morningID = "morning"

    /// The journal id of this routine's sessions ("routine.morning") – also what its daily streak counts.
    public var logID: String { Routine.logID(id) }

    public static func logID(_ id: String) -> String { "routine.\(id)" }

    public var displayTitle: String {
        let own = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return own }
        if id == Routine.morningID { return tr("Morning routine", "Morgenroutine") }
        if isPrayer { return tr("Prayer", "Gebet") }
        return isIncantation ? tr("Incantation", "Incantation") : tr("Routine", "Routine")
    }

    public var activeSteps: [RoutineStep] { steps.filter(\.isEnabled) }

    public var estimatedSeconds: Double { activeSteps.reduce(0) { $0 + $1.estimatedSeconds } }

    /// The routine as stored (sorted keys, so equal routines give equal data).
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    public static func decode(_ data: Data) -> Routine? {
        try? JSONDecoder().decode(Routine.self, from: data)
    }

    enum CodingKeys: String, CodingKey { case id, title, steps, reminder, voice }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.routineValue(.id, default: Routine.morningID)
        title = c.routineValue(.title, default: "")
        steps = c.routineValue(.steps, default: [])
        reminder = c.routineValue(.reminder, default: RoutineReminder())
        voice = c.routineValue(.voice, default: true)
    }

    /// The default morning routine: water, cold shower, teeth, plank, Wim Hof breathing, prayer, incantations.
    /// Prayer and incantations start switched off: they have nothing to play until you add your own text or
    /// recording (importing a prayer or recording for the morning switches them on).
    public static var morning: Routine {
        Routine(id: morningID, steps: [
            RoutineStep(id: "water", kind: .check, effect: .water, symbol: "drop.fill",
                        note: tr("A big glass – or two.", "Ein großes Glas – oder zwei.")),
            RoutineStep(id: "cold-shower", kind: .timer, effect: .cold, symbol: "shower.fill",
                        note: tr("Breathe out slowly and stay calm.", "Langsam ausatmen, ruhig bleiben."),
                        seconds: 120, quickSeconds: [60, 120], cueEvery: 30, autoFinish: true, waterLock: true),
            RoutineStep(id: "teeth", kind: .check, effect: .teeth, symbol: "mouth.fill"),
            RoutineStep(id: "plank", kind: .challenge, effect: .plank, symbol: "figure.core.training",
                        note: tr("Elbows under shoulders, body in one line.", "Ellbogen unter den Schultern, Körper in einer Linie."),
                        seconds: 300, cueEvery: 30),
            RoutineStep(id: "breathing", kind: .breathing, effect: .wimHof, symbol: "wind",
                        note: tr("Sit or lie down – never in water, never while driving. If you feel dizzy, stop and breathe normally.",
                                 "Im Sitzen oder Liegen – nie im Wasser, nie am Steuer. Bei Schwindel aufhören und normal atmen.")),
            RoutineStep(id: "prayer", kind: .prayer, effect: .prayer, symbol: "hands.sparkles", isEnabled: false),
            RoutineStep(id: "incantations", kind: .audio, effect: .affirmation, symbol: "megaphone.fill", isEnabled: false),
        ])
    }

    /// Switched-on steps with nothing to play yet (a prayer without text, incantations without audio) – they need
    /// content before they mean anything in a run. Ask the routine after `resolvingPrayers`: a step linked to the
    /// prayer list only carries its text then.
    public var stepsNeedingContent: [RoutineStep] {
        activeSteps.filter { $0.kind != .check && $0.isEmpty }
    }

    /// A prayer of your prayer list: a routine with one prayer step (its own streak, its own journal entries).
    public static func prayer(id: String = "prayer-" + UUID().uuidString.lowercased(), title: String, note: String = "",
                              parts: [PrayerPart] = [], mode: PrayerMode = .audio) -> Routine {
        Routine(id: id, title: title, steps: [
            RoutineStep(id: "prayer", kind: .prayer, effect: .prayer, title: title, symbol: "hands.sparkles", note: note,
                        prayer: PrayerOptions(mode: mode, parts: parts)),
        ])
    }

    /// A prayer of your prayer list (not the morning routine).
    public var isPrayer: Bool {
        id != Routine.morningID && !steps.isEmpty && steps.allSatisfy { $0.kind == .prayer }
    }

    /// The prayer step of a prayer.
    public var prayerStep: RoutineStep? { steps.first { $0.kind == .prayer } }

    /// An incantation of your list: a routine with one audio step playing your recording – its own streak,
    /// its own journal entries. The recording lives on the device (routine audio folder), never in iCloud.
    public static func incantation(id: String = "incantation-" + UUID().uuidString.lowercased(), title: String,
                                   files: [RoutineAudioFile] = []) -> Routine {
        Routine(id: id, title: title, steps: [
            RoutineStep(id: "incantation", kind: .audio, effect: .affirmation, title: title, symbol: "megaphone.fill",
                        affirmations: AffirmationOptions(files: files)),
        ])
    }

    /// An incantation of your list (not the morning routine).
    public var isIncantation: Bool {
        id != Routine.morningID && !steps.isEmpty && steps.allSatisfy { $0.kind == .audio }
    }

    /// The audio step of an incantation.
    public var audioStep: RoutineStep? { steps.first { $0.kind == .audio } }

    /// "End routine" / "End prayer" / "End incantation" – the end button.
    public var endTitle: String {
        if isPrayer { return tr("End prayer", "Gebet beenden") }
        return isIncantation ? tr("End incantation", "Incantation beenden") : tr("End routine", "Routine beenden")
    }

    /// The question before ending early.
    public var endQuestion: String {
        if isPrayer { return tr("End the prayer?", "Gebet beenden?") }
        return isIncantation ? tr("End the incantation?", "Incantation beenden?") : tr("End the routine?", "Routine beenden?")
    }

    /// How its sessions are filed in the journal: a prayer as prayer, everything else as routine.
    public var logKind: PracticeKind { isPrayer ? .prayer : .routine }

    /// Prayer steps linked to a prayer of your list take its text, mode and what you know by heart.
    public func resolvingPrayers(_ prayers: [Routine]) -> Routine {
        var copy = self
        for i in copy.steps.indices where copy.steps[i].kind == .prayer && copy.steps[i].prayer.isLinked {
            let source = copy.steps[i].prayer.source
            guard let linked = prayers.first(where: { $0.id == source })?.prayerStep else { continue }
            copy.steps[i].prayer.parts = linked.prayer.parts
            copy.steps[i].prayer.mode = linked.prayer.mode
        }
        return copy
    }

    /// A new step of a kind, with sensible settings.
    public static func newStep(_ kind: RoutineStepKind) -> RoutineStep {
        switch kind {
        case .check: return RoutineStep(kind: .check)
        case .timer: return RoutineStep(kind: .timer, seconds: 120, quickSeconds: [60, 120], cueEvery: 30)
        case .challenge: return RoutineStep(kind: .challenge, effect: .other, seconds: 180, cueEvery: 30)
        case .breathing: return RoutineStep(kind: .breathing, effect: .wimHof)
        case .prayer: return RoutineStep(kind: .prayer, effect: .prayer)
        case .audio: return RoutineStep(kind: .audio, effect: .affirmation)
        }
    }
}

/// A prayer read from text: its name, a line under it and its parts.
public struct PrayerImport: Hashable, Sendable {
    public var title: String
    public var note: String
    public var parts: [PrayerPart]

    public init(title: String, note: String = "", parts: [PrayerPart]) {
        self.title = title
        self.note = note
        self.parts = parts
    }
}

/// Prayer texts pasted into the app become parts.
///
/// ```
/// == Morning prayer ==          a new prayer (only needed for several prayers in one text)
/// > Dawn · 2 cycles             the line under its name
///
/// [Standing]                    the position – it stays until the next one
/// # Opening (20 s)              the part's name, optionally how long it takes
/// God, this morning is yours.
///
/// [Bowing]
/// # Bow
/// 3× Before you my ego grows small.    said three times
/// ```
/// Blank lines separate parts.
public enum PrayerText {
    public static func parts(from text: String) -> [PrayerPart] {
        var parts: [PrayerPart] = []
        var posture = ""
        var title = ""
        var seconds: Double?
        var repeats = 1
        var lines: [String] = []

        func flush() {
            let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty || !title.isEmpty {
                parts.append(PrayerPart(id: "part-\(parts.count + 1)", title: title, text: body, posture: posture, seconds: seconds, repeats: repeats))
            }
            title = ""
            seconds = nil
            repeats = 1
            lines = []
        }

        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("[") && line.hasSuffix("]") && line.count > 2 {
                flush()
                posture = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("#") {
                flush()
                let named = splitDuration(line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))
                title = named.title
                seconds = named.seconds
            } else if lines.isEmpty, let counted = splitRepeats(line) {
                repeats = counted.repeats
                if !counted.text.isEmpty { lines.append(counted.text) }
            } else {
                lines.append(line)
            }
        }
        flush()
        return parts
    }

    /// Several prayers in one text, each starting with a line "== Name ==". A text without such a line is one prayer
    /// without a name.
    public static func prayers(from text: String) -> [PrayerImport] {
        var result: [PrayerImport] = []
        var title: String?
        var note: [String] = []
        var body: [String] = []

        func flush() {
            let parts = PrayerText.parts(from: body.joined(separator: "\n"))
            if title != nil || !parts.isEmpty {
                result.append(PrayerImport(title: title ?? "", note: note.joined(separator: " "), parts: parts))
            }
            note = []
            body = []
        }

        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("==") {
                flush()
                title = line.trimmingCharacters(in: CharacterSet(charactersIn: "= "))
            } else if line.hasPrefix(">"), body.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                note.append(line.dropFirst().trimmingCharacters(in: .whitespaces))
            } else {
                body.append(raw)
            }
        }
        flush()
        return result
    }

    /// "3× Words" / "3x Words" → 3 and the words.
    static func splitRepeats(_ line: String) -> (repeats: Int, text: String)? {
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 2, let count = Int(digits), count >= 1 else { return nil }
        var rest = line.dropFirst(digits.count).drop(while: { $0 == " " })
        guard let mark = rest.first, mark == "×" || mark == "x" || mark == "X" else { return nil }
        rest = rest.dropFirst()
        guard rest.isEmpty || rest.first == " " || rest.first == ":" else { return nil }
        let text = rest.drop(while: { $0 == " " || $0 == ":" })
        return (count, String(text))
    }

    /// "Opening (20 s)" → "Opening" and 20.
    static func splitDuration(_ title: String) -> (title: String, seconds: Double?) {
        guard title.hasSuffix(")"), let open = title.lastIndex(of: "(") else { return (title, nil) }
        let inside = title[title.index(after: open)..<title.index(before: title.endIndex)]
            .trimmingCharacters(in: .whitespaces).lowercased()
        let number = inside.replacingOccurrences(of: "sek.", with: "").replacingOccurrences(of: "sek", with: "")
            .replacingOccurrences(of: "s", with: "").trimmingCharacters(in: .whitespaces)
        // "(20 s)", "(20)" – and longer parts as "(2 min)", "(1:30)" or "(1 Min. 30 Sek.)".
        let seconds = Double(number.replacingOccurrences(of: ",", with: ".")) ?? TimeCode.parse(inside)
        guard let value = seconds, value > 0, value <= 3600 else { return (title, nil) }
        return (title[..<open].trimmingCharacters(in: .whitespaces), value)
    }

    /// Slow, clear recitation: about 2 words per second, plus a breath before the next part.
    public static func estimatedSeconds(_ text: String, repeats: Int = 1) -> Double {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        guard words > 0 else { return 10 }
        let times = Double(max(1, repeats))
        return (Double(words) / 2 * times + (times - 1) + 2).rounded()
    }
}

extension KeyedDecodingContainer {
    /// The value for `key`, or `fallback` when it is missing or unreadable.
    func routineValue<T: Decodable>(_ key: Key, default fallback: @autoclosure () -> T) -> T {
        if let value = try? decodeIfPresent(T.self, forKey: key) { return value }
        return fallback()
    }
}
