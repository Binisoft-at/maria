import Foundation
import SwiftData
import MariaCore

struct ImportSummary: Equatable {
    var createdPractices = 0
    var updatedPractices = 0
    var skippedPractices = 0
    var situations = 0
    var collections = 0
    var logs = 0
    var reminders = 0

    var isEmpty: Bool { createdPractices + updatedPractices + situations + logs + reminders == 0 }

    var text: String {
        var parts: [String] = []
        if createdPractices > 0 { parts.append("\(createdPractices) new") }
        if updatedPractices > 0 { parts.append("\(updatedPractices) updated") }
        if situations > 0 { parts.append("\(situations) anchors") }
        if collections > 0 { parts.append("\(collections) collections") }
        if logs > 0 { parts.append("\(logs) journal entries") }
        if reminders > 0 { parts.append("\(reminders) reminders") }
        return parts.isEmpty ? "Nothing changed" : parts.joined(separator: " · ")
    }
}

/// All writes to the library go through here: seeding, CSV import, de-duplication, logging.
@MainActor
enum LibraryService {
    private static let seedVersionKey = "maria.seed.version"

    // MARK: Lookup

    static func practice(externalID: String, in context: ModelContext) -> Practice? {
        guard !externalID.isEmpty else { return nil }
        let id = externalID
        let descriptor = FetchDescriptor<Practice>(predicate: #Predicate { $0.externalID == id })
        return (try? context.fetch(descriptor))?.sorted { $0.createdAt < $1.createdAt }.first
    }

    static func practice(uuid: UUID, in context: ModelContext) -> Practice? {
        let id = uuid
        let descriptor = FetchDescriptor<Practice>(predicate: #Predicate { $0.uuid == id })
        return (try? context.fetch(descriptor))?.first
    }

    static func allPractices(in context: ModelContext) -> [Practice] {
        (try? context.fetch(FetchDescriptor<Practice>())) ?? []
    }

    static func collection(named name: String, in context: ModelContext, create: Bool) -> PracticeCollection? {
        let all = (try? context.fetch(FetchDescriptor<PracticeCollection>())) ?? []
        if let found = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return found }
        guard create else { return nil }
        let palettes = Palette.allCases
        let collection = PracticeCollection(name: name, palette: palettes[abs(name.hashValue) % palettes.count], sortIndex: all.count)
        context.insert(collection)
        return collection
    }

    // MARK: Seed

    /// Inserts or refreshes the built-in library. Never overwrites practices you edited.
    static func seedIfNeeded(_ context: ModelContext, force: Bool = false) {
        let defaults = UserDefaults.standard
        guard force || defaults.string(forKey: seedVersionKey) != SeedLibrary.version else {
            deduplicate(context)
            return
        }
        let result = MariaCSV.parse(SeedLibrary.csv)
        _ = apply(result.bundle, source: .builtIn, in: context, respectUserEdits: true)
        deduplicate(context)
        try? context.save()
        defaults.set(SeedLibrary.version, forKey: seedVersionKey)
    }

    // MARK: Import

    @discardableResult
    static func apply(_ bundle: ImportBundle, source: PracticeSource, in context: ModelContext, respectUserEdits: Bool = false) -> ImportSummary {
        var summary = ImportSummary()
        var collectionsBefore = Set(((try? context.fetch(FetchDescriptor<PracticeCollection>())) ?? []).map { $0.name.lowercased() })

        for spec in bundle.practices {
            let target: Practice
            if let existing = practice(externalID: spec.id, in: context) {
                if respectUserEdits && existing.userEdited {
                    summary.skippedPractices += 1
                    continue
                }
                existing.apply(spec)
                if source != .builtIn {
                    if spec.priority > 0 { existing.priority = spec.priority }
                    if spec.favorite { existing.isFavorite = true }
                    existing.source = existing.source == .builtIn ? .builtIn : source
                }
                if source != .builtIn { existing.isArchived = false }
                target = existing
                summary.updatedPractices += 1
            } else {
                target = Practice(spec: spec, source: source)
                context.insert(target)
                summary.createdPractices += 1
            }
            for name in spec.collections {
                guard let group = collection(named: name, in: context, create: true) else { continue }
                if !collectionsBefore.contains(name.lowercased()) {
                    collectionsBefore.insert(name.lowercased())
                    summary.collections += 1
                }
                if !(target.collections ?? []).contains(where: { $0 === group }) {
                    target.collections = (target.collections ?? []) + [group]
                }
            }
        }

        let existingSituations = (try? context.fetch(FetchDescriptor<Situation>())) ?? []
        for (index, spec) in bundle.situations.enumerated() {
            let situation: Situation
            if let existing = existingSituations.first(where: { $0.externalID == spec.id }) {
                existing.apply(spec)
                situation = existing
            } else {
                situation = Situation(spec: spec, source: source, sortIndex: existingSituations.count + index)
                context.insert(situation)
            }
            var linked = situation.practices ?? []
            for ref in spec.practiceIDs {
                guard let found = practice(externalID: ref, in: context) else { continue }
                if !linked.contains(where: { $0 === found }) { linked.append(found) }
            }
            situation.practices = linked
            summary.situations += 1
        }

        if !bundle.logs.isEmpty {
            let existingLogs = (try? context.fetch(FetchDescriptor<SessionLog>())) ?? []
            for spec in bundle.logs {
                let duplicate = existingLogs.contains { log in
                    abs(log.startedAt.timeIntervalSince(spec.date)) < 60 && abs(log.durationSeconds - spec.duration) < 60
                }
                if duplicate { continue }
                context.insert(SessionLog(startedAt: spec.date, durationSeconds: spec.duration, title: spec.title, kind: spec.kind, source: spec.source, practiceExternalID: spec.practiceID, plannedSeconds: spec.duration, moodBefore: spec.moodBefore, moodAfter: spec.moodAfter, note: spec.note))
                summary.logs += 1
            }
        }

        if !bundle.reminders.isEmpty {
            let existing = (try? context.fetch(FetchDescriptor<Reminder>())) ?? []
            for spec in bundle.reminders {
                if let match = existing.first(where: { $0.practiceExternalID == spec.practiceID && $0.hour == spec.hour && $0.minute == spec.minute }) {
                    match.apply(spec)
                } else {
                    context.insert(Reminder(spec: spec))
                }
                summary.reminders += 1
            }
        }

        try? context.save()
        return summary
    }

    // MARK: Export

    static func exportBundle(practices: [Practice], situations: [Situation] = [], logs: [SessionLog] = [], reminders: [Reminder] = []) -> ImportBundle {
        ImportBundle(
            practices: practices.map(\.spec),
            situations: situations.map(\.spec),
            logs: logs.map(\.spec),
            reminders: reminders.map(\.spec)
        )
    }

    static func exportAll(in context: ModelContext, includeJournal: Bool) -> String {
        let practices = allPractices(in: context).filter { !$0.isArchived }.sorted { $0.createdAt < $1.createdAt }
        let situations = ((try? context.fetch(FetchDescriptor<Situation>())) ?? []).sorted { $0.sortIndex < $1.sortIndex }
        let reminders = (try? context.fetch(FetchDescriptor<Reminder>())) ?? []
        let logs = includeJournal ? ((try? context.fetch(FetchDescriptor<SessionLog>(sortBy: [SortDescriptor(\.startedAt)]))) ?? []) : []
        return MariaCSV.export(exportBundle(practices: practices, situations: situations, logs: logs, reminders: reminders))
    }

    // MARK: Duplicates (seeding on several devices + CloudKit sync)

    static func deduplicate(_ context: ModelContext) {
        let practices = allPractices(in: context)
        let groups = Dictionary(grouping: practices.filter { !$0.externalID.isEmpty }, by: \.externalID)
        for (_, group) in groups where group.count > 1 {
            let sorted = group.sorted { $0.createdAt < $1.createdAt }
            let keeper = sorted[0]
            for duplicate in sorted.dropFirst() {
                keeper.isFavorite = keeper.isFavorite || duplicate.isFavorite
                keeper.isPinned = keeper.isPinned || duplicate.isPinned
                keeper.priority = max(keeper.priority, duplicate.priority)
                keeper.playCount = max(keeper.playCount, duplicate.playCount)
                keeper.userEdited = keeper.userEdited || duplicate.userEdited
                if let d = duplicate.lastPlayedAt, d > (keeper.lastPlayedAt ?? .distantPast) { keeper.lastPlayedAt = d }
                if keeper.plannedAt == nil { keeper.plannedAt = duplicate.plannedAt }
                for c in duplicate.collections ?? [] where !(keeper.collections ?? []).contains(where: { $0 === c }) {
                    keeper.collections = (keeper.collections ?? []) + [c]
                }
                for s in duplicate.situations ?? [] where !(keeper.situations ?? []).contains(where: { $0 === s }) {
                    keeper.situations = (keeper.situations ?? []) + [s]
                }
                context.delete(duplicate)
            }
        }

        let situations = (try? context.fetch(FetchDescriptor<Situation>())) ?? []
        for (_, group) in Dictionary(grouping: situations.filter { !$0.externalID.isEmpty }, by: \.externalID) where group.count > 1 {
            let sorted = group.sorted { $0.createdAt < $1.createdAt }
            let keeper = sorted[0]
            for duplicate in sorted.dropFirst() {
                for p in duplicate.practices ?? [] where !(keeper.practices ?? []).contains(where: { $0 === p }) {
                    keeper.practices = (keeper.practices ?? []) + [p]
                }
                keeper.useCount = max(keeper.useCount, duplicate.useCount)
                context.delete(duplicate)
            }
        }

        let collections = (try? context.fetch(FetchDescriptor<PracticeCollection>())) ?? []
        for (_, group) in Dictionary(grouping: collections, by: { $0.name.lowercased() }) where group.count > 1 {
            let sorted = group.sorted { $0.createdAt < $1.createdAt }
            let keeper = sorted[0]
            for duplicate in sorted.dropFirst() {
                for p in duplicate.practices ?? [] where !(keeper.practices ?? []).contains(where: { $0 === p }) {
                    keeper.practices = (keeper.practices ?? []) + [p]
                }
                context.delete(duplicate)
            }
        }
        try? context.save()
    }

    // MARK: Journal

    @discardableResult
    static func logSession(spec: PracticeSpec, practice: Practice?, startedAt: Date, duration: TimeInterval, completed: Bool, moodBefore: Int, moodAfter: Int, note: String, source: LogSource, in context: ModelContext) -> SessionLog {
        let log = SessionLog(
            startedAt: startedAt,
            durationSeconds: duration,
            title: spec.title,
            kind: spec.kind,
            source: source,
            practiceExternalID: spec.id,
            plannedSeconds: spec.duration,
            moodBefore: moodBefore,
            moodAfter: moodAfter,
            note: note,
            completed: completed,
            deviceName: DeviceInfo.name
        )
        context.insert(log)
        if let practice {
            practice.playCount += 1
            practice.totalPlayedSeconds += duration
            practice.lastPlayedAt = Date()
            if let planned = practice.plannedAt, planned < Date().addingTimeInterval(12 * 3600) {
                practice.plannedAt = nil
            }
        }
        try? context.save()
        SharedSummary.update(context: context)
        return log
    }
}

enum DeviceInfo {
    static var name: String {
        #if os(watchOS)
        return "Apple Watch"
        #elseif os(macOS)
        return "Mac"
        #else
        return "iPhone"
        #endif
    }
}
