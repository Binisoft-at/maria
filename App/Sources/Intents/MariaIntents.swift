import AppIntents
import SwiftData
import MariaCore

enum BreakLength: String, AppEnum {
    case short
    case long

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Break length"
    static let caseDisplayRepresentations: [BreakLength: DisplayRepresentation] = [
        .short: "Short (8 min)",
        .long: "Long (16 min)",
    ]
}

struct StartBreakIntent: AppIntent {
    static let title: LocalizedStringResource = "Start an Ultra-Rest Break"
    static let description = IntentDescription("Starts the short (8 min) or long (16 min) Ultra-Rest break in Maria.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Length", default: .short)
    var length: BreakLength

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingLaunch.practiceID = length == .short ? "ultra-rest-short" : "ultra-rest-long"
        NotificationCenter.default.post(name: .mariaLaunchPractice, object: nil)
        return .result()
    }
}

struct BreatheIntent: AppIntent {
    static let title: LocalizedStringResource = "Breathe"
    static let description = IntentDescription("Opens Maria’s breathing session picker.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingLaunch.route = "breathe"
        NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
        return .result()
    }
}

struct FocusBlockIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Focus Block"
    static let description = IntentDescription("Starts a work block; Maria calls you for the right Ultra-Rest break afterwards.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingLaunch.route = "focus"
        NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
        return .result()
    }
}

struct StartRoutineIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Morning Routine"
    static let description = IntentDescription("Opens Maria and starts your morning routine – e.g. as an automation when your alarm is stopped.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingLaunch.route = "routine"
        NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
        return .result()
    }
}

struct CheckInIntent: AppIntent {
    static let title: LocalizedStringResource = "Check In"
    static let description = IntentDescription("Opens Maria’s check-in: a few quick questions, then the practice that fits and how long.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingLaunch.route = "checkin"
        NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
        return .result()
    }
}

struct PracticeEntity: AppEntity {
    let id: String
    let title: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Practice"
    static let defaultQuery = PracticeQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct PracticeQuery: EntityStringQuery {
    @MainActor
    private func all() -> [PracticeEntity] {
        LibraryService.allPractices(in: MariaStore.shared.mainContext)
            .filter { !$0.isArchived && !$0.externalID.isEmpty }
            .sorted { $0.title < $1.title }
            .map { PracticeEntity(id: $0.externalID, title: $0.title) }
    }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [PracticeEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [PracticeEntity] {
        all().filter { $0.title.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [PracticeEntity] {
        all()
    }
}

struct StartPracticeIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Practice"
    static let description = IntentDescription("Starts any practice from your Maria library.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Practice")
    var practice: PracticeEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingLaunch.practiceID = practice.id
        NotificationCenter.default.post(name: .mariaLaunchPractice, object: nil)
        return .result()
    }
}

struct MariaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartBreakIntent(),
            phrases: [
                "Start a break in \(.applicationName)",
                "Take an Ultra-Rest break with \(.applicationName)",
            ],
            shortTitle: "Ultra-Rest Break",
            systemImageName: "cup.and.saucer"
        )
        AppShortcut(
            intent: BreatheIntent(),
            phrases: ["Breathe with \(.applicationName)"],
            shortTitle: "Breathe",
            systemImageName: "wind"
        )
        AppShortcut(
            intent: CheckInIntent(),
            phrases: [
                "Check in with \(.applicationName)",
                "Start a check-in in \(.applicationName)",
            ],
            shortTitle: "Check In",
            systemImageName: "heart.text.square"
        )
        AppShortcut(
            intent: FocusBlockIntent(),
            phrases: ["Start a focus block in \(.applicationName)"],
            shortTitle: "Focus Block",
            systemImageName: "scope"
        )
        AppShortcut(
            intent: StartRoutineIntent(),
            phrases: [
                "Start my morning routine in \(.applicationName)",
                "Start the morning routine with \(.applicationName)",
                "Starte die Morgenroutine in \(.applicationName)",
                "Morgenroutine mit \(.applicationName) starten",
            ],
            shortTitle: "Morning Routine",
            systemImageName: "sunrise"
        )
        AppShortcut(
            intent: StartPracticeIntent(),
            phrases: ["Start \(\.$practice) in \(.applicationName)"],
            shortTitle: "Start Practice",
            systemImageName: "play.circle"
        )
    }
}
