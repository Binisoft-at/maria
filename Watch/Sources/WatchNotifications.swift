import Foundation
import UserNotifications
import MariaCore

/// What runs on the watch right now – sessions and routines report their start and end, so reminders stay quiet
/// meanwhile (`WatchNotifications`).
@MainActor
enum WatchRunState {
    /// Run id → the routine's id ("" for a session).
    private static var runs: [UUID: String] = [:]

    static func began(_ run: UUID, routineID: String = "") {
        runs[run] = routineID
    }

    static func ended(_ run: UUID) {
        runs[run] = nil
    }

    static var isRunning: Bool { !runs.isEmpty }

    static func isRunning(routineID: String) -> Bool {
        !routineID.isEmpty && runs.values.contains(routineID)
    }
}

/// The iPhone's reminders show up on the watch while the phone is locked: the morning routine ("maria.routine"),
/// practice reminders and the end of a focus block ("maria.start", with the practice in `userInfo["practice"]`).
/// A tap starts it here; "In 10 min" asks again later.
final class WatchNotifications: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = WatchNotifications()
    static let routineCategory = "maria.routine"
    static let startCategory = "maria.start"
    static let focusCategory = "maria.focus"
    static let routineAction = "maria.routine.start"
    static let startAction = "maria.start.now"
    static let snoozeAction = "maria.snooze"

    /// Call at launch, before the app has finished launching, so a tap that launches the app reaches us.
    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let routine = UNNotificationAction(identifier: Self.routineAction, title: tr("Start", "Starten"), options: [.foreground])
        let start = UNNotificationAction(identifier: Self.startAction, title: tr("Start", "Starten"), options: [.foreground])
        let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: tr("In 10 min", "In 10 Min."), options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.routineCategory, actions: [routine, snooze], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Self.startCategory, actions: [start, snooze], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Self.focusCategory, actions: [start], intentIdentifiers: [], options: []),
        ])
    }

    /// Like the iPhone: while a session or routine runs on the watch, a reminder waits quietly in the list – no banner,
    /// no sound over the silence or the guidance – and the wake-up call of the routine that is already running is not
    /// shown at all.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let content = notification.request.content
        let isRoutineCall = content.categoryIdentifier == Self.routineCategory || (content.userInfo["route"] as? String) == "routine"
        Task { @MainActor in
            if isRoutineCall && WatchRunState.isRunning(routineID: RoutineStore.shared.morning.id) {
                completionHandler([])
            } else if WatchRunState.isRunning {
                completionHandler([.list])
            } else {
                completionHandler([.banner, .sound, .list])
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let action = response.actionIdentifier
        guard action != UNNotificationDismissActionIdentifier else {
            completionHandler()
            return
        }
        if action == Self.snoozeAction {
            snooze(content)
            completionHandler()
            return
        }
        let category = content.categoryIdentifier
        let practiceID = content.userInfo["practice"] as? String ?? ""
        let route = content.userInfo["route"] as? String ?? ""
        let request: WatchLaunchRequest?
        if category == Self.routineCategory || route == "routine" {
            request = .routine(force: true)
        } else if !practiceID.isEmpty {
            request = .practice(practiceID)
        } else {
            request = nil
        }
        if let request {
            Task { @MainActor in WatchLaunch.request(request) }
        }
        completionHandler()
    }

    /// The same reminder again in 10 minutes, on the watch.
    private func snooze(_ content: UNNotificationContent) {
        guard let copy = content.mutableCopy() as? UNMutableNotificationContent else { return }
        let request = UNNotificationRequest(identifier: "maria.snooze.\(UUID().uuidString)", content: copy,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))
        let center = UNUserNotificationCenter.current()
        // The watch may never have asked for its own notifications (the iPhone's are mirrored without it).
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.add(request)
        }
    }
}
