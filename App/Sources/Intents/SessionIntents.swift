import AppIntents
import SwiftData
import MariaCore

// Intents that start something in Maria – they open the app, which shows the session.

enum BreakLength: String, AppEnum {
    case short
    case long

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Break length"
    static let caseDisplayRepresentations: [BreakLength: DisplayRepresentation] = [
        .short: "Short (8 min)",
        .long: "Long (16 min)",
    ]

    var practiceID: String { self == .short ? "ultra-rest-short" : "ultra-rest-long" }
}

struct StartBreakIntent: AppIntent {
    static let title: LocalizedStringResource = "Start an Ultra-Rest Break"
    static let description = IntentDescription("Starts the short (8 min) or long (16 min) Ultra-Rest break in Maria.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Length", default: .short)
    var length: BreakLength

    @Parameter(title: "Start right away", default: true)
    var startRightAway: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Start a \(\.$length) break") {
            \.$startRightAway
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(practiceID: length.practiceID, autoBegin: startRightAway)
        return .result()
    }
}

struct BreatheIntent: AppIntent {
    static let title: LocalizedStringResource = "Breathe"
    static let description = IntentDescription("Opens Maria’s breathing session picker.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(route: "breathe")
        return .result()
    }
}

struct StartRoutineIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Morning Routine"
    static let description = IntentDescription("Opens Maria and starts your morning routine – e.g. as an automation when your alarm is stopped.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(route: "routine")
        return .result()
    }
}

/// The morning routine, a prayer or an incantation – by name ("Pray … with Maria").
struct StartRoutineItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Prayer or Routine"
    static let description = IntentDescription("Starts your morning routine, a prayer of your prayer list or one of your incantations.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Routine")
    var routine: RoutineEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Start \(\.$routine)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(route: "routine/\(routine.id)")
        return .result()
    }
}

struct CheckInIntent: AppIntent {
    static let title: LocalizedStringResource = "Check In"
    static let description = IntentDescription("Opens Maria’s check-in: a few quick questions, then the practice that fits and how long.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(route: "checkin")
        return .result()
    }
}

struct StartPracticeIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Practice"
    static let description = IntentDescription("Starts any practice from your Maria library.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Practice")
    var practice: PracticeEntity

    @Parameter(title: "Start right away", default: true)
    var startRightAway: Bool

    init() {}

    init(practice: PracticeEntity, startRightAway: Bool = true) {
        self.practice = practice
        self.startRightAway = startRightAway
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Start \(\.$practice)") {
            \.$startRightAway
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(practiceID: practice.id, autoBegin: startRightAway)
        return .result()
    }
}

/// A practice from Spotlight or Shortcuts: opens it, ready to begin (nothing starts on its own).
struct OpenPracticeIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Practice"
    static let description = IntentDescription("Opens a practice in Maria, ready to begin.")

    @Parameter(title: "Practice")
    var target: PracticeEntity

    init() {}

    init(target: PracticeEntity) {
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(practiceID: target.id)
        return .result()
    }
}
