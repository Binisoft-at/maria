import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import MariaCore

enum LibraryMode: String, CaseIterable, Identifiable {
    case browse, cards, list
    var id: String { rawValue }
    var title: String {
        switch self {
        case .browse: return "Browse"
        case .cards: return "Cards"
        case .list: return "List"
        }
    }
    var symbol: String {
        switch self {
        case .browse: return "rectangle.stack"
        case .cards: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case smart, title, duration, recent, mostPlayed, priority, planned, newest
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smart: return "Smart (pinned, priority, recent)"
        case .title: return "Title"
        case .duration: return "Duration"
        case .recent: return "Recently played"
        case .mostPlayed: return "Most played"
        case .priority: return "Priority"
        case .planned: return "Planned date"
        case .newest: return "Newest"
        }
    }
}

enum LibraryGrouping: String, CaseIterable, Identifiable {
    case kind, collection, duration, priority, source, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .kind: return "Kind"
        case .collection: return "Collection"
        case .duration: return "Length"
        case .priority: return "Priority"
        case .source: return "Source"
        case .none: return "No grouping"
        }
    }
}

enum DurationBucket: String, CaseIterable, Identifiable {
    case any, quick, short, medium, long
    var id: String { rawValue }
    var title: String {
        switch self {
        case .any: return "Any length"
        case .quick: return "Under 5 min"
        case .short: return "5–15 min"
        case .medium: return "15–30 min"
        case .long: return "30+ min"
        }
    }
    func contains(_ seconds: Double) -> Bool {
        switch self {
        case .any: return true
        case .quick: return seconds < 300
        case .short: return seconds >= 300 && seconds < 900
        case .medium: return seconds >= 900 && seconds < 1800
        case .long: return seconds >= 1800
        }
    }
    static func bucket(for seconds: Double) -> DurationBucket {
        [.quick, .short, .medium, .long].first { $0.contains(seconds) } ?? .any
    }
}

struct PracticeGroup: Identifiable {
    let title: String
    let items: [Practice]
    var id: String { title }
}

enum LibraryOrganizer {
    static func sort(_ items: [Practice], by sort: LibrarySort) -> [Practice] {
        items.sorted { a, b in
            switch sort {
            case .smart:
                if a.isPinned != b.isPinned { return a.isPinned }
                if a.priority != b.priority { return a.priority > b.priority }
                if a.isFavorite != b.isFavorite { return a.isFavorite }
                return (a.lastPlayedAt ?? .distantPast, b.title) > (b.lastPlayedAt ?? .distantPast, a.title)
            case .title: return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            case .duration: return a.durationSeconds < b.durationSeconds
            case .recent: return (a.lastPlayedAt ?? .distantPast) > (b.lastPlayedAt ?? .distantPast)
            case .mostPlayed: return a.playCount > b.playCount
            case .priority: return (a.priority, b.title) > (b.priority, a.title)
            case .planned: return (a.plannedAt ?? .distantFuture) < (b.plannedAt ?? .distantFuture)
            case .newest: return a.createdAt > b.createdAt
            }
        }
    }

    static func group(_ items: [Practice], by grouping: LibraryGrouping) -> [PracticeGroup] {
        switch grouping {
        case .none:
            return [PracticeGroup(title: "", items: items)]
        case .kind:
            return PracticeKind.allCases.compactMap { kind in
                let matching = items.filter { $0.kind == kind }
                return matching.isEmpty ? nil : PracticeGroup(title: kind.pluralTitle, items: matching)
            }
        case .collection:
            var groups: [String: [Practice]] = [:]
            for item in items {
                let names = item.collectionList.map(\.name)
                if names.isEmpty { groups["No collection", default: []].append(item) }
                for name in names { groups[name, default: []].append(item) }
            }
            return groups.keys.sorted { a, b in
                if a == "No collection" { return false }
                if b == "No collection" { return true }
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }.map { PracticeGroup(title: $0, items: groups[$0] ?? []) }
        case .duration:
            return [DurationBucket.quick, .short, .medium, .long].compactMap { bucket in
                let matching = items.filter { bucket.contains($0.durationSeconds) }
                return matching.isEmpty ? nil : PracticeGroup(title: bucket.title, items: matching)
            }
        case .priority:
            return [3, 2, 1, 0].compactMap { p in
                let matching = items.filter { $0.priority == p }
                let title = ["No priority", "Low priority", "Medium priority", "High priority"][p]
                return matching.isEmpty ? nil : PracticeGroup(title: title, items: matching)
            }
        case .source:
            return PracticeSource.allCases.compactMap { source in
                let matching = items.filter { $0.source == source }
                return matching.isEmpty ? nil : PracticeGroup(title: source.title, items: matching)
            }
        }
    }
}

/// A CSV that is only generated when the user actually shares or saves it
/// (ShareLink otherwise rebuilds its item on every view update).
struct LazyCSV: Transferable {
    let name: String
    let build: @MainActor @Sendable () -> String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { item in
            let csv = await item.build()
            let base = item.name.slug.isEmpty ? "maria-export" : item.name.slug
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(base).csv")
            try Data(csv.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }

    static func practices(_ practices: [Practice], name: String) -> LazyCSV {
        LazyCSV(name: name) { MariaCSV.export(LibraryService.exportBundle(practices: practices)) }
    }
}
