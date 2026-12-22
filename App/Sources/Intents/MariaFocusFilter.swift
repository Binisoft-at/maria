import AppIntents
import Foundation
import MariaCore

/// Settings → Focus → (a Focus) → Focus Filters → Maria: which Maria notifications this Focus lets through –
/// e.g. "Work: break calls only", "Sleep: none". Works with the `filterCriteria` every Maria notification carries
/// (`MariaNotificationKind`). No entitlement needed.
struct MariaFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Maria Notifications"
    static let description = IntentDescription("Choose which Maria notifications this Focus lets through.")

    @Parameter(title: "Practice reminders", default: false)
    var reminders: Bool

    @Parameter(title: "Morning routine", default: true)
    var routine: Bool

    @Parameter(title: "Break calls", default: true)
    var breaks: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Maria", subtitle: "\(summary)")
    }

    private var summary: String {
        var parts: [String] = []
        if routine { parts.append(tr("Morning routine", "Morgenroutine")) }
        if breaks { parts.append(tr("Break calls", "Pausenrufe")) }
        if reminders { parts.append(tr("Reminders", "Erinnerungen")) }
        return parts.isEmpty ? tr("No notifications", "Keine Mitteilungen") : parts.joined(separator: ", ")
    }

    var appContext: FocusFilterAppContext {
        var allowed: [String] = []
        if reminders { allowed.append(MariaNotificationKind.reminder.rawValue) }
        if routine { allowed.append(MariaNotificationKind.routine.rawValue) }
        if breaks { allowed.append(MariaNotificationKind.focus.rawValue) }
        return FocusFilterAppContext(notificationFilterPredicate: NSPredicate(format: "SELF IN %@", allowed))
    }

    func perform() async throws -> some IntentResult {
        .result()
    }
}
