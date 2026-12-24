import Foundation

// CONTRACT STUB – the coach agent replaces the bodies; keep the signatures.

public enum MindCoachPrompt {
    /// Raised when an instruction changes.
    public static let version = 1
    /// The fixed system prompt (English, byte-stable: no dates, counts or data).
    public static let system: [String] = []

    /// Context lines sent before the person's text in a user turn. `now` is the kit's AIPromptContext.now().
    /// `brief` is sent on the first turn of a conversation; `notes` carry what the person did with proposals.
    public static func contextLines(now: String, style: MindCoachStyle, brief: String?, notes: [String]) -> [String] { [now] }

    /// A short brief of today's state for the first turn (scores, open goals, check-in count). No private text.
    public static func brief(from snapshot: MindCoachSnapshot) -> String { "" }

    /// Plain-text recap of earlier exchanges to seed a fresh conversation (no thinking blocks, no tool calls).
    public static func recap(_ exchanges: [(person: String, maria: String)]) -> String { "" }
}

public enum MindCoachTools {
    /// The tools in a fixed order (the order is part of the cached prompt).
    public static var specs: [MindToolSpec] { [] }

    /// Runs a tool against the snapshot. `inputJSON` is the call's input object as JSON text.
    public static func run(name: String, inputJSON: String, snapshot: MindCoachSnapshot) -> MindToolOutcome { .failure("unknown tool") }

    /// The note the next user turn carries after the person answered a proposal card.
    public static func note(for proposal: MindProposal, accepted: Bool) -> String { "" }
}
