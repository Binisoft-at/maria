import Foundation
import UserNotifications
import MariaCore

extension Notification.Name {
    /// A routine reminder was tapped on the watch – the root view opens the morning routine.
    static let mariaWatchOpenRoutine = Notification.Name("maria.watch.openRoutine")
}

/// The iPhone's routine reminders (category "maria.routine") show up on the watch while the phone is locked;
/// tapping one opens the morning routine here, ready to go.
final class WatchNotifications: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = WatchNotifications()
    static let routineCategory = "maria.routine"
    static let startAction = "maria.routine.start"

    /// Set by a tap until the root view has opened the routine (the tap may have launched the app).
    @MainActor static var routinePending = false

    /// Call at launch, before the app has finished launching, so a tap that launches the app reaches us.
    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let start = UNNotificationAction(identifier: Self.startAction, title: tr("Start", "Starten"), options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.routineCategory, actions: [start], intentIdentifiers: [], options: []),
        ])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let isRoutine = response.notification.request.content.categoryIdentifier == Self.routineCategory
        if isRoutine && response.actionIdentifier != UNNotificationDismissActionIdentifier {
            Task { @MainActor in
                WatchNotifications.routinePending = true
                NotificationCenter.default.post(name: .mariaWatchOpenRoutine, object: nil)
            }
        }
        completionHandler()
    }
}
