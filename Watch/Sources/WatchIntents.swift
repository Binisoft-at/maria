import AppIntents
import Foundation
import SwiftData
import MariaCore

// MARK: - Launch requests

/// What the watch should open – from a notification, Siri or the Shortcuts app, the Action button, a complication
/// (maria://…) or the Smart Stack. The root view consumes it as soon as it is on screen (the request may have
/// launched the app).
enum WatchLaunchRequest: Equatable {
    /// The morning routine. `force` false (a complication): if it is already done today, just show home.
    case routine(force: Bool)
    /// A prayer or incantation of the lists, started right away.
    case routineID(String)
    /// A practice by its id (library or built-in).
    case practice(String)
    /// The favorite breathing: start it now, or open its setup.
    case breathe(start: Bool)
    /// A page of the home screen.
    case page(WatchHomePage)
    /// The prayers page, scrolled to the incantations.
    case incantations
}

extension Notification.Name {
    /// A launch request is waiting in `WatchLaunch.pending`.
    static let mariaWatchLaunch = Notification.Name("maria.watch.launch")
}

@MainActor
enum WatchLaunch {
    /// Set until the root view has handled it.
    static var pending: WatchLaunchRequest?

    static func request(_ request: WatchLaunchRequest) {
        pending = request
        NotificationCenter.default.post(name: .mariaWatchLaunch, object: nil)
    }

    /// The links of the complications: maria://routine, maria://breathe, maria://prayers, maria://incantations and
    /// maria://home. Anything else is ignored.
    static func request(for url: URL) -> WatchLaunchRequest? {
        guard url.scheme?.lowercased() == "maria",
              let host = URLComponents(url: url, resolvingAgainstBaseURL: false)?.host?.lowercased() else { return nil }
        switch host {
        case "routine": return .routine(force: false)
        case "breathe": return .breathe(start: false)
        case "prayers": return .page(.prayers)
        case "incantations": return .incantations
        case "home": return .page(.now)
        default: return nil
        }
    }
}

// MARK: - Intents (Siri, Shortcuts, Action button, Smart Stack)

struct StartWatchRoutineIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Morning Routine"
    static let description = IntentDescription("Starts your morning routine on the watch.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchLaunch.request(.routine(force: true))
        return .result()
    }
}

struct StartWatchBreathingIntent: AppIntent {
    static let title: LocalizedStringResource = "Breathe"
    static let description = IntentDescription("Starts the breathing you use most, for the minutes you chose last.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchLaunch.request(.breathe(start: true))
        return .result()
    }
}

enum WatchBreakLength: String, AppEnum {
    case short
    case long

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Break length"
    static let caseDisplayRepresentations: [WatchBreakLength: DisplayRepresentation] = [
        .short: "Short (8 min)",
        .long: "Long (16 min)",
    ]
}

struct StartWatchBreakIntent: AppIntent {
    static let title: LocalizedStringResource = "Start an Ultra-Rest Break"
    static let description = IntentDescription("Starts the short (8 min) or long (16 min) Ultra-Rest break on the watch.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Length", default: .short)
    var length: WatchBreakLength

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchLaunch.request(.practice(length == .short ? "ultra-rest-short" : "ultra-rest-long"))
        return .result()
    }
}

/// A practice to start on the watch: your favorites first, then the built-in library.
struct WatchPracticeEntity: AppEntity {
    let id: String
    let title: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Practice"
    static let defaultQuery = WatchPracticeQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct WatchPracticeQuery: EntityStringQuery {
    @MainActor
    private func all() -> [WatchPracticeEntity] {
        var seen = Set<String>()
        var result: [WatchPracticeEntity] = []
        let descriptor = FetchDescriptor<Practice>(predicate: #Predicate<Practice> { $0.isFavorite && !$0.isArchived },
                                                   sortBy: [SortDescriptor(\Practice.title)])
        let favorites = (try? MariaStore.shared.mainContext.fetch(descriptor)) ?? []
        for practice in favorites where !practice.externalID.isEmpty && seen.insert(practice.externalID).inserted {
            result.append(WatchPracticeEntity(id: practice.externalID, title: practice.title))
        }
        for spec in WatchLibrary.builtIns where seen.insert(spec.id).inserted {
            result.append(WatchPracticeEntity(id: spec.id, title: spec.title))
        }
        return result
    }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [WatchPracticeEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [WatchPracticeEntity] {
        all().filter { $0.title.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [WatchPracticeEntity] {
        all()
    }
}

struct StartWatchPracticeIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Practice"
    static let description = IntentDescription("Starts a practice from your favorites or Maria's library on the watch.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Practice")
    var practice: WatchPracticeEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchLaunch.request(.practice(practice.id))
        return .result()
    }
}

/// A prayer or an incantation of your lists (they come from the iPhone).
struct WatchPrayerEntity: AppEntity {
    let id: String
    let title: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Prayer"
    static let defaultQuery = WatchPrayerQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct WatchPrayerQuery: EntityStringQuery {
    @MainActor
    private func all() -> [WatchPrayerEntity] {
        let store = RoutineStore.shared
        let prayers = store.prayers.filter { !($0.prayerStep?.prayer.parts.isEmpty ?? true) }
        let incantations = store.incantations.filter { !($0.audioStep?.affirmations.isEmpty ?? true) }
        return (prayers + incantations).map { WatchPrayerEntity(id: $0.id, title: $0.displayTitle) }
    }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [WatchPrayerEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [WatchPrayerEntity] {
        all().filter { $0.title.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [WatchPrayerEntity] {
        all()
    }
}

struct StartWatchPrayerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Prayer"
    static let description = IntentDescription("Starts a prayer or an incantation of your lists on the watch.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Prayer")
    var prayer: WatchPrayerEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchLaunch.request(.routineID(prayer.id))
        return .result()
    }
}

/// The watch's own shortcuts: Siri on the watch, the Shortcuts app, the Action button (Ultra) and Smart Stack
/// suggestions. German phrases live in Watch/Resources/AppShortcuts.xcstrings.
struct WatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartWatchRoutineIntent(),
            phrases: [
                "Start my morning routine in \(.applicationName)",
                "Start the morning routine with \(.applicationName)",
            ],
            shortTitle: "Morning Routine",
            systemImageName: "sunrise"
        )
        AppShortcut(
            intent: StartWatchBreathingIntent(),
            phrases: [
                "Breathe with \(.applicationName)",
                "Start breathing in \(.applicationName)",
            ],
            shortTitle: "Breathe",
            systemImageName: "wind"
        )
        AppShortcut(
            intent: StartWatchBreakIntent(),
            phrases: [
                "Start a break in \(.applicationName)",
                "Take an Ultra-Rest break with \(.applicationName)",
            ],
            shortTitle: "Ultra-Rest Break",
            systemImageName: "cup.and.saucer"
        )
        AppShortcut(
            intent: StartWatchPrayerIntent(),
            phrases: [
                "Pray \(\.$prayer) with \(.applicationName)",
                "Play \(\.$prayer) in \(.applicationName)",
            ],
            shortTitle: "Prayer",
            systemImageName: "hands.sparkles"
        )
        AppShortcut(
            intent: StartWatchPracticeIntent(),
            phrases: ["Start \(\.$practice) in \(.applicationName)"],
            shortTitle: "Start Practice",
            systemImageName: "play.circle"
        )
    }
}
