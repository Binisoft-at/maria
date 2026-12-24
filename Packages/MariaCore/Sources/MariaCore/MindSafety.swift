import Foundation

// CONTRACT STUB – the safety agent replaces the bodies; keep the signatures.

/// Questions that no model may answer. Checked before anything is sent, answered with fixed text.
public enum SafetyNotice: String, Codable, CaseIterable, Sendable {
    case emergency, crisis, medication

    public func text(region: String? = nil) -> String { "" }
    public var title: String { "" }
}

/// Public emergency and crisis lines for a region.
public struct HelpNumbers: Equatable, Sendable {
    public var emergency: String
    public var crisis: String?
    public init(region: String?) { emergency = "112"; crisis = nil }
}

public enum SafetyCheck {
    public static func notice(for text: String) -> SafetyNotice? { nil }
    /// Softer signs of a hard time that don't stop the chat but show the help numbers next to the answer.
    public static func mayNeedCare(_ text: String) -> Bool { false }
}

/// Removes e-mail addresses, keys, IBANs and phone numbers (and the given names) before text leaves the device.
public enum PrivacyFilter {
    public static let mark = "[removed]"
    public static func scrub(_ text: String, names: [String] = []) -> String { text }
}
