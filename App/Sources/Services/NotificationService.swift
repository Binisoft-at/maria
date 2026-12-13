import Foundation
import UserNotifications
import MariaCore

/// Local notifications: reminders and the end of a focus block.
@MainActor
final class NotificationService: NSObject {
    static let shared = NotificationService()
    static let startCategory = "maria.start"
    static let startAction = "maria.start.now"
    static let routineCategory = "maria.routine"
    static let routineAction = "maria.routine.start"
    private static let routinePrefix = "maria.routine."
    private static let focusID = "maria.focus.end"

    private let center = UNUserNotificationCenter.current()

    func configure() {
        center.delegate = self
        let start = UNNotificationAction(identifier: Self.startAction, title: String(localized: "Start now"), options: [.foreground])
        let category = UNNotificationCategory(identifier: Self.startCategory, actions: [start], intentIdentifiers: [], options: [])
        let startRoutine = UNNotificationAction(identifier: Self.routineAction, title: tr("Start", "Starten"), options: [.foreground])
        let routine = UNNotificationCategory(identifier: Self.routineCategory, actions: [startRoutine], intentIdentifiers: [], options: [])
        center.setNotificationCategories([category, routine])
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func reschedule(reminders: [Reminder], titles: [String: String]) async {
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix("maria.reminder.") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let active = reminders.filter(\.isEnabled)
        guard !active.isEmpty else { return }
        _ = await requestAuthorization()
        for reminder in active {
            let days = reminder.weekdays.isEmpty ? [0] : reminder.weekdays
            for day in days {
                var components = DateComponents()
                components.hour = reminder.hour
                components.minute = reminder.minute
                if day > 0 { components.weekday = day }
                let content = UNMutableNotificationContent()
                let practiceTitle = titles[reminder.practiceExternalID] ?? ""
                content.title = reminder.title.isEmpty ? (practiceTitle.isEmpty ? String(localized: "Time for a pause") : practiceTitle) : reminder.title
                content.body = practiceTitle.isEmpty ? String(localized: "A few minutes for yourself.") : String(localized: "\(practiceTitle) is ready when you are.")
                content.sound = .default
                content.categoryIdentifier = Self.startCategory
                content.userInfo = ["practice": reminder.practiceExternalID]
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                let request = UNNotificationRequest(identifier: "maria.reminder.\(reminder.uuid.uuidString).\(day)", content: content, trigger: trigger)
                try? await center.add(request)
            }
        }
    }

    /// The morning routine's reminder: one repeating notification per chosen weekday (or one for every day).
    func rescheduleRoutine(_ routine: Routine) async {
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix(Self.routinePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let reminder = routine.reminder
        guard reminder.isEnabled, !routine.activeSteps.isEmpty else { return }
        _ = await requestAuthorization()
        let days = reminder.weekdays.isEmpty ? [0] : reminder.weekdays
        for day in days {
            var components = DateComponents()
            components.hour = reminder.hour
            components.minute = reminder.minute
            if day > 0 { components.weekday = day }
            let content = UNMutableNotificationContent()
            content.title = routine.displayTitle
            content.body = tr("Good morning! \(routine.activeSteps.count) steps, about \(TimeCode.minutes(routine.estimatedSeconds)) – let’s go.",
                              "Guten Morgen! \(routine.activeSteps.count) Schritte, etwa \(TimeCode.minutes(routine.estimatedSeconds)) – los geht’s.")
            content.sound = .default
            content.categoryIdentifier = Self.routineCategory
            content.userInfo = ["route": "routine"]
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: "\(Self.routinePrefix)\(day)", content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    func scheduleFocusEnd(at date: Date, practiceID: String, isLong: Bool) async {
        _ = await requestAuthorization()
        cancelFocus()
        let interval = date.timeIntervalSinceNow
        guard interval > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = isLong ? String(localized: "Time for a long break") : String(localized: "Time for a short break")
        content.body = isLong ? String(localized: "100 minutes of work done. 16 min Ultra-Rest + workout.") : String(localized: "50 minutes of work done. 8 min Ultra-Rest + workout.")
        content.sound = .default
        content.categoryIdentifier = Self.startCategory
        content.userInfo = ["practice": practiceID]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.focusID, content: content, trigger: trigger))
    }

    func cancelFocus() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.focusID])
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let practiceID = response.notification.request.content.userInfo["practice"] as? String ?? ""
        let route = response.notification.request.content.userInfo["route"] as? String ?? ""
        let dismissed = response.actionIdentifier == UNNotificationDismissActionIdentifier
        // Works even when the tap launched the app: RootView picks this up as soon as it appears.
        Task { @MainActor in
            if !practiceID.isEmpty {
                PendingLaunch.practiceID = practiceID
                NotificationCenter.default.post(name: .mariaLaunchPractice, object: nil)
            } else if !route.isEmpty, !dismissed {
                PendingLaunch.route = route
                NotificationCenter.default.post(name: .mariaLaunchRoute, object: nil)
            }
        }
        completionHandler()
    }
}
