import Foundation
import SwiftData
import MariaCore

enum PracticeSource: String, Codable, CaseIterable {
    case builtIn = "builtin"
    case imported
    case custom

    var title: String {
        switch self {
        case .builtIn: return String(localized: "Built-in")
        case .imported: return String(localized: "Imported")
        case .custom: return String(localized: "Created by you")
        }
    }
}

/// A practice in the library. The timeline lives as JSON inside, everything else is queryable.
/// CloudKit rules: every property has a default, relationships are optional, no unique constraints.
@Model
final class Practice {
    var uuid: UUID = UUID()
    var externalID: String = ""
    var title: String = ""
    var subtitle: String = ""
    var summary: String = ""
    var kindRaw: String = "meditation"
    var tagsRaw: String = ""
    var styleRaw: String = "calm"
    var voice: String = ""
    var soundscapeRaw: String = "none"
    var paletteRaw: String = "dusk"
    var symbol: String = "sparkles"
    var durationSeconds: Double = 0
    var segmentsData: Data = Data()
    var cuesData: Data = Data()
    var notesData: Data = Data()
    var isFavorite: Bool = false
    var isPinned: Bool = false
    var priority: Int = 0
    var plannedAt: Date? = nil
    var sourceRaw: String = "custom"
    var userEdited: Bool = false
    var playCount: Int = 0
    var totalPlayedSeconds: Double = 0
    var lastPlayedAt: Date? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var isArchived: Bool = false

    @Relationship(deleteRule: .nullify, inverse: \PracticeCollection.practices)
    var collections: [PracticeCollection]? = []

    @Relationship(deleteRule: .nullify, inverse: \Situation.practices)
    var situations: [Situation]? = []

    init(spec: PracticeSpec, source: PracticeSource) {
        self.uuid = UUID()
        self.createdAt = Date()
        self.sourceRaw = source.rawValue
        apply(spec)
        self.priority = spec.priority
        self.isFavorite = spec.favorite
    }

    // MARK: Typed accessors

    var kind: PracticeKind {
        get { PracticeKind(rawValue: kindRaw) ?? .custom }
        set { kindRaw = newValue.rawValue }
    }

    var style: VoiceStyle {
        get { VoiceStyle(rawValue: styleRaw) ?? kind.defaultStyle }
        set { styleRaw = newValue.rawValue }
    }

    var soundscape: Soundscape {
        get { Soundscape(rawValue: soundscapeRaw) ?? .silence }
        set { soundscapeRaw = newValue.rawValue }
    }

    var palette: Palette {
        get { Palette(rawValue: paletteRaw) ?? kind.defaultPalette }
        set { paletteRaw = newValue.rawValue }
    }

    var source: PracticeSource {
        get { PracticeSource(rawValue: sourceRaw) ?? .custom }
        set { sourceRaw = newValue.rawValue }
    }

    var tags: [String] {
        get { tagsRaw.split(separator: ";").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        set { tagsRaw = Practice.tagsText(newValue) }
    }

    var segments: [Segment] {
        get { (try? JSONDecoder().decode([Segment].self, from: segmentsData)) ?? [] }
        set {
            segmentsData = Practice.encoded(newValue)
            durationSeconds = newValue.reduce(0) { $0 + $1.duration }
        }
    }

    var cues: [Cue] {
        get { (try? JSONDecoder().decode([Cue].self, from: cuesData)) ?? [] }
        set { cuesData = Practice.encoded(newValue) }
    }

    var notes: [PracticeNote] {
        get { (try? JSONDecoder().decode([PracticeNote].self, from: notesData)) ?? [] }
        set { notesData = Practice.encoded(newValue) }
    }

    static func tagsText(_ tags: [String]) -> String {
        tags.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ";")
    }

    static func encoded<T: Encodable>(_ value: T) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }

    /// Equal apart from their ids – every parse of the seed (and of an import) generates new ones.
    static func sameContent<T: Equatable>(_ old: [T], _ new: [T], id: WritableKeyPath<T, UUID>) -> Bool {
        guard old.count == new.count else { return false }
        let blank = UUID(uuidString: "00000000-0000-0000-0000-000000000000") ?? UUID()
        return zip(old, new).allSatisfy { pair in
            var a = pair.0
            var b = pair.1
            a[keyPath: id] = blank
            b[keyPath: id] = blank
            return a == b
        }
    }

    var collectionList: [PracticeCollection] { (collections ?? []).filter { !$0.isHidden } }
    var situationList: [Situation] { (situations ?? []).filter { !$0.isHidden } }

    var durationText: String { TimeCode.minutes(durationSeconds) }

    var isOverdue: Bool {
        guard let plannedAt else { return false }
        return plannedAt < Date()
    }

    /// Platform-independent snapshot used by the player, editor and exporter.
    var spec: PracticeSpec {
        PracticeSpec(
            id: externalID.isEmpty ? uuid.uuidString.lowercased() : externalID,
            title: title,
            subtitle: subtitle,
            summary: summary,
            kind: kind,
            tags: tags,
            collections: collectionList.map(\.name),
            segments: segments,
            cues: cues,
            notes: notes,
            style: style,
            voice: voice,
            soundscape: soundscape,
            palette: palette,
            symbol: symbol,
            priority: priority,
            favorite: isFavorite
        )
    }

    /// Copies everything from a spec except personal state (favorite, plays, plan).
    ///
    /// Writes only what really changes: re-seeding after an app update applies every built-in practice, and each
    /// written record is uploaded to iCloud by every device (and merged there as a conflict). Unchanged segments,
    /// cues and notes keep their ids.
    func apply(_ spec: PracticeSpec) {
        var changed = false
        func update<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Practice, Value>, _ value: Value) {
            guard self[keyPath: keyPath] != value else { return }
            self[keyPath: keyPath] = value
            changed = true
        }
        update(\.externalID, spec.id)
        update(\.title, spec.title)
        update(\.subtitle, spec.subtitle)
        update(\.summary, spec.summary)
        update(\.kindRaw, spec.kind.rawValue)
        update(\.tagsRaw, Practice.tagsText(spec.tags))
        update(\.styleRaw, spec.style.rawValue)
        update(\.voice, spec.voice)
        update(\.soundscapeRaw, spec.soundscape.rawValue)
        update(\.paletteRaw, spec.palette.rawValue)
        update(\.symbol, spec.symbol.isEmpty ? spec.kind.symbol : spec.symbol)
        if !Practice.sameContent(segments, spec.segments, id: \.id) {
            segmentsData = Practice.encoded(spec.segments)
            changed = true
        }
        update(\.durationSeconds, spec.duration)
        if !Practice.sameContent(cues, spec.cues, id: \.id) {
            cuesData = Practice.encoded(spec.cues)
            changed = true
        }
        if !Practice.sameContent(notes, spec.notes, id: \.id) {
            notesData = Practice.encoded(spec.notes)
            changed = true
        }
        if changed { updatedAt = Date() }
    }

    func matches(search text: String) -> Bool {
        let needle = text.trimmingCharacters(in: .whitespaces).lowercased()
        if needle.isEmpty { return true }
        if title.lowercased().contains(needle) || subtitle.lowercased().contains(needle) || summary.lowercased().contains(needle) { return true }
        if tagsRaw.lowercased().contains(needle) || kind.title.lowercased().contains(needle) { return true }
        if collectionList.contains(where: { $0.name.lowercased().contains(needle) }) { return true }
        return false
    }
}
