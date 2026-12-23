import AppIntents
import SwiftData
import MariaCore

// Intents that answer or record something without opening the app.

enum MoodLevel: String, AppEnum {
    case heavy, low, okay, good, bright

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mood"
    static let caseDisplayRepresentations: [MoodLevel: DisplayRepresentation] = [
        .heavy: DisplayRepresentation(title: "Heavy", image: DisplayRepresentation.Image(systemName: "cloud.heavyrain")),
        .low: DisplayRepresentation(title: "Low", image: DisplayRepresentation.Image(systemName: "cloud")),
        .okay: DisplayRepresentation(title: "Okay", image: DisplayRepresentation.Image(systemName: "cloud.sun")),
        .good: DisplayRepresentation(title: "Good", image: DisplayRepresentation.Image(systemName: "sun.min")),
        .bright: DisplayRepresentation(title: "Bright", image: DisplayRepresentation.Image(systemName: "sun.max")),
    ]

    /// 1 heavy … 5 bright – the journal's mood scale.
    var level: Int {
        switch self {
        case .heavy: return 1
        case .low: return 2
        case .okay: return 3
        case .good: return 4
        case .bright: return 5
        }
    }
}

enum EnergyLevel: String, AppEnum {
    case drained, tired, steady, awake, wired

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Energy"
    static let caseDisplayRepresentations: [EnergyLevel: DisplayRepresentation] = [
        .drained: "Drained",
        .tired: "Tired",
        .steady: "Steady",
        .awake: "Awake",
        .wired: "Wired",
    ]

    /// 1 drained … 5 wired – the check-in's energy scale.
    var level: Int {
        switch self {
        case .drained: return 1
        case .tired: return 2
        case .steady: return 3
        case .awake: return 4
        case .wired: return 5
        }
    }
}

/// A one-line check-in: the mood (and, if you like, the energy) is kept like a check-in on this device – and, with
/// the switch in Settings, saved to Apple Health as State of Mind. Siri answers with the practice that fits.
struct LogMoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Log My Mood"
    // App Store Connect rejects intent texts that contain "Apple" (ITMS-90626) – scripts/ci/intent_lint.py checks it.
    static let description = IntentDescription("Notes how you feel right now – as a quick check-in, and in the Health app if you turned that on. Maria suggests what fits.")

    @Parameter(title: "Mood", requestValueDialog: "How do you feel right now?")
    var mood: MoodLevel

    @Parameter(title: "Energy")
    var energy: EnergyLevel?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$mood)") {
            \.$energy
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        var answers = CheckInAnswers(energy: energy?.level ?? 3, pleasantness: mood.level)
        answers.minutes = 10
        let practices = LibraryService.allPractices(in: IntentBridge.context)
        // Siri suggests unasked: faith content only once it was chosen (the same rule as Today and the check-in).
        let result = CheckIn.recommend(answers, catalog: CheckInStore.catalog(practices.filter(SuggestionRule.mayPropose)))
        if IntentBridge.isRealRun {
            CheckInStore.save(CheckInRecord(date: now, answers: answers, result: result))
            #if os(iOS)
            await HealthService.shared.saveCheckIn(answers, date: now)
            #endif
        }
        let moodTitle = Mood(rawValue: mood.level)?.title ?? ""
        var line = tr("Noted: \(moodTitle).", "Eingetragen: \(moodTitle).")
        if let pick = result.primary,
           let practice = practices.first(where: { $0.externalID == pick.practiceID && !$0.isArchived }) {
            line += " " + tr("\(practice.title) would fit now – \(pick.minutes) min.",
                             "Jetzt würde \(practice.title) passen – \(pick.minutes) Min.")
        }
        return .result(dialog: "\(line)")
    }
}

/// "How long did I meditate today?" – the same minutes Today and Thalia count (sessions in Maria and logged ones;
/// sleep sounds and routine steps are sessions, but no mindful minutes).
struct TodayMinutesIntent: AppIntent {
    static let title: LocalizedStringResource = "Mindful Minutes Today"
    static let description = IntentDescription("Tells you how many mindful minutes you have today, and how far it is to your daily goal.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let today = MindfulToday.measure(in: IntentBridge.context)
        let goal = UserDefaults.standard.integer(forKey: Prefs.dailyGoalMinutes)
        var line: String
        if today.sessions == 0 {
            line = tr("No mindful minutes yet today – two minutes of breathing are a good start.",
                      "Heute noch keine Achtsamkeitsminuten – zwei Minuten Atmen sind ein guter Anfang.")
        } else {
            line = today.sessions == 1
                ? tr("Today: \(today.minutes) mindful minutes in one session.", "Heute: \(today.minutes) Achtsamkeitsminuten in einer Sitzung.")
                : tr("Today: \(today.minutes) mindful minutes in \(today.sessions) sessions.",
                     "Heute: \(today.minutes) Achtsamkeitsminuten in \(today.sessions) Sitzungen.")
            if goal > 0 {
                line += " " + (today.minutes >= goal
                    ? tr("Daily goal of \(goal) min reached.", "Tagesziel von \(goal) Min. erreicht.")
                    : tr("\(goal - today.minutes) min to your daily goal.", "Noch \(goal - today.minutes) Min. bis zum Tagesziel."))
            }
        }
        return .result(value: today.minutes, dialog: "\(line)")
    }
}

/// Today's mindful minutes, by the rules of the Thalia exchange and the shared summary.
enum MindfulToday {
    struct Count {
        var minutes: Int
        var sessions: Int
    }

    @MainActor
    static func measure(in context: ModelContext, now: Date = Date()) -> Count {
        let start = Calendar.current.startOfDay(for: now)
        let descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate { $0.startedAt >= start })
        let today = ((try? context.fetch(descriptor)) ?? []).filter { log in
            MariaExchange.delivers(MariaExchangeSession(uuid: "", startedAt: log.startedAt, durationSeconds: log.durationSeconds,
                                                        kindRaw: log.kindRaw, completed: log.completed, sourceRaw: log.sourceRaw))
        }
        let counted = today.filter { !MariaExchange.kindsWithoutMinutes.contains($0.kindRaw) }
        let seconds = counted.reduce(0.0) { $0 + max(0, $1.durationSeconds) }
        return Count(minutes: Int((seconds / 60).rounded()), sessions: counted.count)
    }
}
