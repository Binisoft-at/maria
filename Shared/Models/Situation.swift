import Foundation
import SwiftData
import MariaCore

/// A recurring situation ("Before a hard conversation") with the practices that help – an "Anchor".
@Model
final class Situation {
    var uuid: UUID = UUID()
    var externalID: String = ""
    var title: String = ""
    var detail: String = ""
    var symbol: String = "lifepreserver"
    var paletteRaw: String = "ember"
    var styleRaw: String = ""
    var sortIndex: Int = 0
    var useCount: Int = 0
    var lastUsedAt: Date? = nil
    var createdAt: Date = Date()
    var sourceRaw: String = "custom"
    var practices: [Practice]? = []

    init(spec: SituationSpec, source: PracticeSource, sortIndex: Int = 0) {
        self.uuid = UUID()
        self.createdAt = Date()
        self.sourceRaw = source.rawValue
        self.sortIndex = sortIndex
        apply(spec)
    }

    func apply(_ spec: SituationSpec) {
        externalID = spec.id
        title = spec.title
        detail = spec.detail
        symbol = spec.symbol
        paletteRaw = spec.palette.rawValue
        styleRaw = spec.style?.rawValue ?? ""
    }

    var palette: Palette {
        get { Palette(rawValue: paletteRaw) ?? .ember }
        set { paletteRaw = newValue.rawValue }
    }

    var style: VoiceStyle? {
        get { VoiceStyle(rawValue: styleRaw) }
        set { styleRaw = newValue?.rawValue ?? "" }
    }

    /// Deleted built-in anchors are hidden (not deleted) so re-seeding on another device or
    /// after an update can't bring them back. Reuses `sourceRaw` – no CloudKit schema change.
    var isHidden: Bool { sourceRaw == Situation.hiddenSource }
    static let hiddenSource = "hidden"

    func hide() { sourceRaw = Situation.hiddenSource }

    var practiceList: [Practice] {
        (practices ?? []).filter { !$0.isArchived }.sorted { $0.durationSeconds < $1.durationSeconds }
    }

    var spec: SituationSpec {
        SituationSpec(id: externalID.isEmpty ? title.slug : externalID, title: title, detail: detail, symbol: symbol, palette: palette, style: style, practiceIDs: practiceList.map { $0.externalID })
    }
}
