import Foundation
import SwiftData
import MariaCore

/// A user-defined group of practices ("Mornings", "Ultra-Rest" …).
@Model
final class PracticeCollection {
    var uuid: UUID = UUID()
    var name: String = ""
    var symbol: String = "square.stack"
    var paletteRaw: String = "dusk"
    var sortIndex: Int = 0
    var createdAt: Date = Date()
    var practices: [Practice]? = []

    init(name: String, symbol: String = "square.stack", palette: Palette = .dusk, sortIndex: Int = 0) {
        self.uuid = UUID()
        self.name = name
        self.symbol = symbol
        self.paletteRaw = palette.rawValue
        self.sortIndex = sortIndex
        self.createdAt = Date()
    }

    var palette: Palette {
        get { Palette(rawValue: paletteRaw) ?? .dusk }
        set { paletteRaw = newValue.rawValue }
    }

    /// Deleted built-in collections keep a negative sort index instead of being deleted, so
    /// re-seeding can't revive them. Reuses `sortIndex` – no CloudKit schema change.
    var isHidden: Bool { sortIndex < 0 }

    func hide() { sortIndex = -1 }

    var practiceList: [Practice] {
        (practices ?? []).filter { !$0.isArchived }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
}
