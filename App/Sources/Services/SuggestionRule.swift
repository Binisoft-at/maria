import Foundation
import MariaCore

/// What Maria may suggest on her own (buddy design v1.0: spiritual content only when chosen).
///
/// Applies wherever Maria proposes something unasked: the Today hero, the check-in result (and Today's "From your
/// check-in"), Siri's mood dialog and any buddy invitation or empty-state suggestion. The library, World Traditions,
/// search and anchors stay unfiltered – opening them is already a deliberate choice. Nothing here is stored: the rule
/// is computed from the practice and the goals in UserDefaults.
enum SuggestionRule {
    /// Prayer is chosen: the prayer goal (onboarding or Settings), or the person keeps their own prayer list.
    static var prayerChosen: Bool {
        if UserGoal.saved.contains(.prayer) { return true }
        guard let data = UserDefaults.standard.data(forKey: RoutineStore.prayersKey) else { return false }
        return !(RoutineStore.decodeList(data) ?? []).isEmpty
    }

    /// Faith content: a prayer, or a practice tagged with a religious tradition (see `SpiritualContent`).
    static func isSpiritual(_ practice: Practice) -> Bool {
        SpiritualContent.isSpiritual(kind: practice.kind, tags: practice.tags)
    }

    /// Non-spiritual practices always; spiritual ones only when the person chose them: the prayer goal is set, or the
    /// practice is a favourite, pinned, planned, played before, or their own (created or imported).
    static func mayPropose(_ practice: Practice) -> Bool {
        guard isSpiritual(practice) else { return true }
        if practice.isFavorite || practice.isPinned || practice.plannedAt != nil { return true }
        if practice.playCount > 0 || practice.lastPlayedAt != nil { return true }
        if practice.source == .custom || practice.source == .imported { return true }
        return prayerChosen
    }
}
