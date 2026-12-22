import Foundation

/// Faith content: prayers and practices from a religious tradition (Buddhist, Vedic, Islamic, Christian …).
///
/// Maria offers them in the library, in World Traditions and in search like everything else – browsing is a deliberate
/// choice. Suggestions Maria makes on her own (Today, the check-in, Siri) only include them once someone chose them;
/// the app decides that (`SuggestionRule`). Body, breath and focus techniques that merely come from a tradition
/// (yoga nidra, trataka, kapalabhati, qigong standing, loving-kindness) are not faith content.
public enum SpiritualContent {
    /// Tags that mark a practice as faith content (compared in lower case).
    public static let tags: Set<String> = [
        "buddhist", "zen", "theravada", "tibetan", "vedic", "kundalini", "mantra", "chanting",
        "islam", "muslim", "dhikr", "christian", "contemplative", "prayer",
    ]

    /// A prayer, or a practice tagged with one of `tags`.
    public static func isSpiritual(kind: PracticeKind, tags practiceTags: [String]) -> Bool {
        if kind == .prayer { return true }
        return practiceTags.contains { tags.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
    }
}

extension PracticeSpec {
    /// Faith content – see `SpiritualContent`.
    public var isSpiritual: Bool { SpiritualContent.isSpiritual(kind: kind, tags: tags) }
}
