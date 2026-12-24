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
        if createdPractices > 0 { parts.append(String(localized: "\(createdPractices) new")) }
        if updatedPractices > 0 { parts.append(String(localized: "\(updatedPractices) updated")) }
        if situations > 0 { parts.append(String(localized: "\(situations) anchors")) }
        if collections > 0 { parts.append(String(localized: "\(collections) collections")) }
        if logs > 0 { parts.append(String(localized: "\(logs) history entries")) }
        if reminders > 0 { parts.append(String(localized: "\(reminders) reminders")) }
        return parts.isEmpty ? String(localized: "Nothing changed") : parts.joined(separator: " · ")
    }
}

/// All writes to the library go through here: seeding, CSV import, de-duplication, logging.
@MainActor
enum LibraryService {
    private nonisolated static let seedVersionKey = "maria.seed.version"
    private nonisolated static let seedLanguageKey = "maria.seed.language"

    // MARK: Lookup

    nonisolated static func practice(externalID: String, in context: ModelContext) -> Practice? {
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

    nonisolated static func allPractices(in context: ModelContext) -> [Practice] {
        (try? context.fetch(FetchDescriptor<Practice>())) ?? []
    }

    /// Finds a collection by name (including hidden ones). `revive` un-hides a hidden match.
    nonisolated static func collection(named name: String, in context: ModelContext, create: Bool, revive: Bool = true) -> PracticeCollection? {
        let all = (try? context.fetch(FetchDescriptor<PracticeCollection>())) ?? []
        if let found = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            if revive && found.isHidden { found.sortIndex = all.count }
            return found
        }
        guard create else { return nil }
        // The same colour for the same name on every device and launch (`hashValue` is random per launch,
        // and `abs` of it can trap).
        let palettes = Palette.allCases
        let seed = name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
        let collection = PracticeCollection(name: name, palette: palettes[seed % palettes.count], sortIndex: all.count)
        context.insert(collection)
        return collection
    }

    // MARK: Seed

    /// Seeding (it parses the 127 KB seed and compares every built-in practice) and merging duplicates, on a context
    /// of their own away from the main thread – the first screen stays responsive after an app update. The main
    /// context picks the saved changes up by itself. Nonisolated, so the worker (and its context) is made off the
    /// main actor too – a model actor made on the main thread would do its work there.
    nonisolated static func prepareLibrary(_ container: ModelContainer) async {
        await LibraryWorker(modelContainer: container).seedIfNeeded()
    }

    /// Merges duplicates (records from another device) away from the main thread – only when there are any.
    nonisolated static func deduplicateInBackground(_ container: ModelContainer) async {
        await LibraryWorker(modelContainer: container).deduplicate()
    }

    /// Inserts or refreshes the built-in library. Never overwrites practices you edited.
    nonisolated static func seedIfNeeded(_ context: ModelContext, force: Bool = false) {
        let defaults = UserDefaults.standard
        let language = AppLanguage.current
        let previous = defaults.string(forKey: seedLanguageKey).flatMap(AppLanguage.init(rawValue:)) ?? .en
        guard force || defaults.string(forKey: seedVersionKey) != SeedLibrary.version || previous != language else {
            deduplicate(context)
            return
        }
        let bundle = SeedLibrary.bundle(for: language)
        if previous != language {
            relabelBuiltIns(context, from: previous, to: language, situations: bundle.situations)
        }
        _ = apply(bundle, source: .builtIn, in: context, respectUserEdits: true)
        deduplicate(context)
        try? context.save()
        defaults.set(SeedLibrary.version, forKey: seedVersionKey)
        defaults.set(language.rawValue, forKey: seedLanguageKey)
    }

    /// After a language switch the built-in collections get their names and the built-in situations their texts
    /// in the new language (practices follow through the normal re-seed; your own edits stay).
    private nonisolated static func relabelBuiltIns(_ context: ModelContext, from old: AppLanguage, to new: AppLanguage, situations specs: [SituationSpec]) {
        // Every name map parses the whole seed in two languages – build each once, not once per collection
        // (that froze the main thread for seconds on a language switch).
        let germanNames = SeedLibrary.collectionNames(for: .de)
        let oldNames = old == .de ? germanNames : SeedLibrary.collectionNames(for: old)
        let newNames = new == .de ? germanNames : SeedLibrary.collectionNames(for: new)
        var rename: [String: String] = [:]
        for english in germanNames.keys {
            rename[(oldNames[english] ?? english).lowercased()] = newNames[english] ?? english
        }
        for collection in (try? context.fetch(FetchDescriptor<PracticeCollection>())) ?? [] {
            if let target = rename[collection.name.lowercased()], target != collection.name {
                collection.name = target
            }
        }
        for situation in (try? context.fetch(FetchDescriptor<Situation>())) ?? [] where situation.sourceRaw == PracticeSource.builtIn.rawValue {
            guard let spec = specs.first(where: { $0.id == situation.externalID }) else { continue }
            situation.title = spec.title
            situation.detail = spec.detail
        }
    }

    // MARK: Import

    /// Names of the collections that come with the built-in library (both languages).
    static let builtInCollectionNames: Set<String> = Set(
        (MariaCSV.parse(SeedLibrary.csv).bundle.practices + MariaCSV.parse(SeedLibrary.csvDE).bundle.practices)
            .flatMap(\.collections).map { $0.lowercased() }
    )

    /// Re-seeding (`source == .builtIn`) only adds what is missing: it never revives hidden
    /// practices, anchors or collections, never re-files existing practices into collections and
    /// never overwrites anchors. Imports from CSV update everything they mention.
    @discardableResult
    nonisolated static func apply(_ bundle: ImportBundle, source: PracticeSource, in context: ModelContext, respectUserEdits: Bool = false) -> ImportSummary {
        let seeding = source == .builtIn
        var summary = ImportSummary()
        var collectionsBefore = Set(((try? context.fetch(FetchDescriptor<PracticeCollection>())) ?? []).filter { !$0.isHidden }.map { $0.name.lowercased() })

        // Imports may come with more words than fit their segments – stretch those so the voice never runs
        // into the next part (the built-in library is already timed this way).
        for incoming in bundle.practices {
            let spec = incoming.fittedToSpeech()
            let target: Practice
            var isNew = false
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
                isNew = true
            }
            guard !seeding || isNew else { continue }
            for name in spec.collections {
                guard let group = collection(named: name, in: context, create: true, revive: !seeding), !group.isHidden else { continue }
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
                if seeding { continue }
                let wasHidden = existing.isHidden
                existing.apply(spec)
                if wasHidden { existing.sourceRaw = source.rawValue }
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
            // A session that starts within a minute of a known one with about the same length is already there.
            // Indexed by minute, so importing a long history doesn't compare every row with the whole journal;
            // rows of this file count as known too (the same row twice is imported once).
            var known: [Int: [(start: Date, seconds: Double)]] = [:]
            // Clamped: `Int` has 32 bits on the watch, and an imported date can be any year.
            func minute(_ date: Date) -> Int { Int(max(-1e9, min(1e9, (date.timeIntervalSinceReferenceDate / 60).rounded(.down)))) }
            for log in (try? context.fetch(FetchDescriptor<SessionLog>())) ?? [] {
                known[minute(log.startedAt), default: []].append((start: log.startedAt, seconds: log.durationSeconds))
            }
            for spec in bundle.logs {
                let key = minute(spec.date)
                let duplicate = ((key - 1)...(key + 1)).contains { slot in
                    (known[slot] ?? []).contains { abs($0.start.timeIntervalSince(spec.date)) < 60 && abs($0.seconds - spec.duration) < 60 }
                }
                if duplicate { continue }
                context.insert(SessionLog(startedAt: spec.date, durationSeconds: spec.duration, title: spec.title, kind: spec.kind, source: spec.source, practiceExternalID: spec.practiceID, plannedSeconds: spec.duration, moodBefore: spec.moodBefore, moodAfter: spec.moodAfter, note: spec.note))
                known[key, default: []].append((start: spec.date, seconds: spec.duration))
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
        let situations = ((try? context.fetch(FetchDescriptor<Situation>())) ?? []).filter { !$0.isHidden }.sorted { $0.sortIndex < $1.sortIndex }
        let reminders = (try? context.fetch(FetchDescriptor<Reminder>())) ?? []
        let logs = includeJournal ? ((try? context.fetch(FetchDescriptor<SessionLog>(sortBy: [SortDescriptor(\.startedAt)]))) ?? []) : []
        return MariaCSV.export(exportBundle(practices: practices, situations: situations, logs: logs, reminders: reminders))
    }

    // MARK: Duplicates (seeding on several devices + CloudKit sync)

    /// A quick look for records that exist twice (only their ids are read). The common answer is no – then the full
    /// merge, which loads every practice with its timeline, doesn't run at all.
    nonisolated static func hasDuplicates(_ context: ModelContext) -> Bool {
        var practices = FetchDescriptor<Practice>()
        practices.propertiesToFetch = [\.externalID]
        let ids = ((try? context.fetch(practices)) ?? []).map(\.externalID).filter { !$0.isEmpty }
        if Set(ids).count != ids.count { return true }
        var situations = FetchDescriptor<Situation>()
        situations.propertiesToFetch = [\.externalID]
        let situationIDs = ((try? context.fetch(situations)) ?? []).map(\.externalID).filter { !$0.isEmpty }
        if Set(situationIDs).count != situationIDs.count { return true }
        var collections = FetchDescriptor<PracticeCollection>()
        collections.propertiesToFetch = [\.name]
        let names = ((try? context.fetch(collections)) ?? []).map { $0.name.lowercased() }
        return Set(names).count != names.count
    }

    nonisolated static func deduplicate(_ context: ModelContext) {
        guard hasDuplicates(context) else { return }
        func oldestFirst<T: AnyObject>(_ items: [T], created: (T) -> Date, id: (T) -> UUID) -> [T] {
            items.sorted { (created($0), id($0).uuidString) < (created($1), id($1).uuidString) }
        }

        // Practices: keep the oldest record (the same one on every device), take the content of the
        // most recent user edit, and merge personal state.
        let practices = allPractices(in: context)
        let groups = Dictionary(grouping: practices.filter { !$0.externalID.isEmpty && !$0.isDeleted }, by: \.externalID)
        for (_, group) in groups where group.count > 1 {
            let sorted = oldestFirst(group, created: { $0.createdAt }, id: { $0.uuid })
            let keeper = sorted[0]
            if let edited = sorted.filter(\.userEdited).max(by: { $0.updatedAt < $1.updatedAt }), edited !== keeper {
                keeper.apply(edited.spec)
                keeper.userEdited = true
            }
            for duplicate in sorted.dropFirst() {
                keeper.isFavorite = keeper.isFavorite || duplicate.isFavorite
                keeper.isPinned = keeper.isPinned || duplicate.isPinned
                keeper.isArchived = keeper.isArchived || duplicate.isArchived
                keeper.priority = max(keeper.priority, duplicate.priority)
                keeper.playCount += duplicate.playCount
                keeper.totalPlayedSeconds += duplicate.totalPlayedSeconds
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

        // Anchors: hidden wins, links are merged.
        let situations = (try? context.fetch(FetchDescriptor<Situation>())) ?? []
        for (_, group) in Dictionary(grouping: situations.filter { !$0.externalID.isEmpty && !$0.isDeleted }, by: \.externalID) where group.count > 1 {
            let sorted = oldestFirst(group, created: { $0.createdAt }, id: { $0.uuid })
            let keeper = sorted[0]
            for duplicate in sorted.dropFirst() {
                if duplicate.isHidden { keeper.hide() }
                for p in duplicate.practices ?? [] where !(keeper.practices ?? []).contains(where: { $0 === p }) {
                    keeper.practices = (keeper.practices ?? []) + [p]
                }
                keeper.useCount += duplicate.useCount
                context.delete(duplicate)
            }
        }

        // Collections (by name): hidden wins, members are merged.
        let collections = (try? context.fetch(FetchDescriptor<PracticeCollection>())) ?? []
        for (_, group) in Dictionary(grouping: collections.filter { !$0.isDeleted }, by: { $0.name.lowercased() }) where group.count > 1 {
            let sorted = oldestFirst(group, created: { $0.createdAt }, id: { $0.uuid })
            let keeper = sorted[0]
            for duplicate in sorted.dropFirst() {
                if duplicate.isHidden { keeper.hide() }
                for p in duplicate.practices ?? [] where !(keeper.practices ?? []).contains(where: { $0 === p }) {
                    keeper.practices = (keeper.practices ?? []) + [p]
                }
                context.delete(duplicate)
            }
        }
        // Runs on every activation and every iCloud download – only write when something was merged.
        if context.hasChanges { try? context.save() }
    }

    /// Deletes an anchor, or hides it if it is built in (so re-seeding can't bring it back).
    static func remove(_ situation: Situation, in context: ModelContext) {
        if situation.sourceRaw == PracticeSource.builtIn.rawValue {
            situation.hide()
        } else {
            context.delete(situation)
        }
        try? context.save()
    }

    /// Deletes a collection, or hides it if it comes with the built-in library.
    static func remove(_ collection: PracticeCollection, in context: ModelContext) {
        if builtInCollectionNames.contains(collection.name.lowercased()) {
            collection.hide()
        } else {
            context.delete(collection)
        }
        try? context.save()
    }

    // MARK: Journal

    @discardableResult
    static func logSession(spec: PracticeSpec, practice: Practice?, startedAt: Date, duration: TimeInterval, completed: Bool, moodBefore: Int, moodAfter: Int, note: String, source: LogSource, in context: ModelContext) -> SessionLog {
        let log = insertSession(spec: spec, practice: practice, startedAt: startedAt, duration: duration, completed: completed,
                                moodBefore: moodBefore, moodAfter: moodAfter, note: note, source: source, in: context)
        try? context.save()
        SharedSummary.update(context: context)
        return log
    }

    /// Like `logSession`, but says whether the journal entry really reached the store: nil when saving failed.
    /// The entry then stays inserted in the context, so `retrySave(in:)` can save it later without logging it twice.
    /// Success texts, a celebration and the streak belong after a non-nil result only.
    @discardableResult
    static func recordSession(spec: PracticeSpec, practice: Practice?, startedAt: Date, duration: TimeInterval, completed: Bool, moodBefore: Int, moodAfter: Int, note: String, source: LogSource, in context: ModelContext) -> SessionLog? {
        let log = insertSession(spec: spec, practice: practice, startedAt: startedAt, duration: duration, completed: completed,
                                moodBefore: moodBefore, moodAfter: moodAfter, note: note, source: source, in: context)
        do {
            try context.save()
        } catch {
            return nil
        }
        SharedSummary.update(context: context)
        return log
    }

    /// Saves what is still pending in the context – e.g. a journal entry whose first save failed. True when
    /// everything is saved (also when nothing was pending).
    @discardableResult
    static func retrySave(in context: ModelContext) -> Bool {
        guard context.hasChanges else { return true }
        do {
            try context.save()
        } catch {
            return false
        }
        SharedSummary.update(context: context)
        return true
    }

    /// Inserts the journal entry and counts the play on the practice – without saving.
    private static func insertSession(spec: PracticeSpec, practice: Practice?, startedAt: Date, duration: TimeInterval, completed: Bool, moodBefore: Int, moodAfter: Int, note: String, source: LogSource, in context: ModelContext) -> SessionLog {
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
        // The practice may have been deleted or merged away while the session ran – look it up again.
        let live: Practice?
        if let practice, practice.modelContext != nil, !practice.isDeleted {
            live = practice
        } else {
            live = Self.practice(externalID: spec.id, in: context)
        }
        if let live {
            live.playCount += 1
            live.totalPlayedSeconds += duration
            live.lastPlayedAt = Date()
            if let planned = live.plannedAt, planned < Date().addingTimeInterval(12 * 3600) {
                live.plannedAt = nil
            }
        }
        return log
    }
}

/// Library work on its own context, away from the main thread.
@ModelActor
actor LibraryWorker {
    func seedIfNeeded() {
        LibraryService.seedIfNeeded(modelContext)
    }

    func deduplicate() {
        LibraryService.deduplicate(modelContext)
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
