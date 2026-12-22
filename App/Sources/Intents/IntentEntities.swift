import AppIntents
import CoreSpotlight
import SwiftData
import MariaCore

// MARK: - Practice

/// A practice of the library – for Siri ("Start Box Breathing in Maria"), Shortcuts and Spotlight.
struct PracticeEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Practice"
    static let defaultQuery = PracticeQuery()

    /// The practice's external id (the same on every device).
    let id: String
    let title: String
    /// "Breathing · 5 min"
    let subtitle: String
    let symbol: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)", image: DisplayRepresentation.Image(systemName: symbol))
    }

    init(id: String, title: String, subtitle: String, symbol: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
    }

    /// Plain values of a practice – safe to hand to another thread.
    init(_ practice: Practice) {
        self.init(id: practice.externalID, title: practice.title,
                  subtitle: practice.kind.title + " · " + practice.durationText,
                  symbol: practice.symbol.isEmpty ? practice.kind.symbol : practice.symbol)
    }
}

struct PracticeQuery: EntityStringQuery {
    @MainActor
    private func practices() -> [Practice] {
        LibraryService.allPractices(in: IntentBridge.context)
            .filter { !$0.isArchived && !$0.externalID.isEmpty }
    }

    /// One entity per id (the same practice can exist twice until iCloud merged it).
    @MainActor
    private func entities(_ list: [Practice]) -> [PracticeEntity] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.externalID).inserted }.map(PracticeEntity.init)
    }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [PracticeEntity] {
        let wanted = Set(identifiers)
        return entities(practices().filter { wanted.contains($0.externalID) })
    }

    @MainActor
    func entities(matching string: String) async throws -> [PracticeEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return try await suggestedEntities() }
        return entities(practices()
            .filter { $0.title.localizedCaseInsensitiveContains(query) || $0.subtitle.localizedCaseInsensitiveContains(query) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
    }

    /// What Siri learns as spoken values and Shortcuts offers first: favorites, what you played lately and the
    /// breaks – not all hundred practices.
    @MainActor
    func suggestedEntities() async throws -> [PracticeEntity] {
        let all = practices()
        let favorites = all.filter(\.isFavorite).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let recent = all.filter { $0.lastPlayedAt != nil }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
            .prefix(15)
        let breaks = all.filter { $0.externalID == "ultra-rest-short" || $0.externalID == "ultra-rest-long" }
        var picked = entities(favorites + Array(recent) + breaks)
        if picked.count < 12 {
            // A new library: the most used ones fill up the list (faith content only once it was chosen).
            let more = all.filter(SuggestionRule.mayPropose).sorted { $0.playCount > $1.playCount }.prefix(20)
            picked = entities(favorites + Array(recent) + breaks + Array(more))
        }
        return Array(picked.prefix(30))
    }
}

// MARK: - Morning routine, prayers, incantations

/// The morning routine, a prayer or an incantation of your lists. Their titles are your own – they are never put
/// into Spotlight, only answered to Siri and Shortcuts on this device.
struct RoutineEntity: AppEntity {
    enum Kind: String, Sendable {
        case morning, prayer, incantation
    }

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Routine"
    static let defaultQuery = RoutineQuery()

    /// The routine's id ("morning", "prayer-…", "incantation-…").
    let id: String
    let title: String
    let kind: Kind
    let minutes: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)", image: DisplayRepresentation.Image(systemName: symbol))
    }

    private var subtitle: String {
        let type: String
        switch kind {
        case .morning: type = tr("Morning routine", "Morgenroutine")
        case .prayer: type = tr("Prayer", "Gebet")
        case .incantation: type = tr("Incantation", "Incantation")
        }
        return minutes > 0 ? type + " · " + tr("\(minutes) min", "\(minutes) Min.") : type
    }

    private var symbol: String {
        switch kind {
        case .morning: return "sunrise"
        case .prayer: return "hands.sparkles"
        case .incantation: return "megaphone"
        }
    }

    init(id: String, title: String, kind: Kind, minutes: Int) {
        self.id = id
        self.title = title
        self.kind = kind
        self.minutes = minutes
    }

    init(_ routine: Routine) {
        let kind: Kind = routine.id == Routine.morningID ? .morning : (routine.isIncantation ? .incantation : .prayer)
        self.init(id: routine.id, title: routine.displayTitle, kind: kind,
                  minutes: Int((routine.estimatedSeconds / 60).rounded()))
    }
}

struct RoutineQuery: EntityStringQuery {
    /// The morning routine first, then the prayer list and the incantations that can play here.
    @MainActor
    private func all() -> [RoutineEntity] {
        let store = RoutineStore.shared
        var list = [RoutineEntity(store.morning)]
        list += store.prayers.map(RoutineEntity.init)
        list += store.incantations.filter { store.isPlayable($0) }.map(RoutineEntity.init)
        return list
    }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [RoutineEntity] {
        let wanted = Set(identifiers)
        return all().filter { wanted.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [RoutineEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return all() }
        return all().filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    @MainActor
    func suggestedEntities() async throws -> [RoutineEntity] {
        all()
    }
}
