import Foundation
import SwiftData
import UserNotifications
import MariaCore

/// What a Maria notification is about – its `filterCriteria`, so a Focus filter (`MariaFocusFilter`) can let some
/// through and hold others back, and its thread in Notification Center.
enum MariaNotificationKind: String {
    /// A practice reminder you set up.
    case reminder
    /// The morning routine's wake-up call.
    case routine
    /// The end of a focus block: time for the break.
    case focus

    var threadIdentifier: String { "maria.\(rawValue)" }

    /// How the system ranks it in the notification summary and the stack.
    var relevanceScore: Double {
        switch self {
        case .routine: return 1.0
        case .focus: return 0.8
        case .reminder: return 0.4
        }
    }
}

/// Local notifications: reminders, the morning routine and the end of a focus block – each with "in 10 minutes".
@MainActor
final class NotificationService: NSObject {
    static let shared = NotificationService()
    nonisolated static let startCategory = "maria.start"
    nonisolated static let startAction = "maria.start.now"
    nonisolated static let routineCategory = "maria.routine"
    nonisolated static let routineAction = "maria.routine.start"
    nonisolated static let focusCategory = "maria.focus"
    /// "In 10 minutes": the same notification again later – nothing starts.
    nonisolated static let snoozeAction = "maria.snooze"
    nonisolated static let snoozeMinutes = 10
    private nonisolated static let snoozePrefix = "maria.snooze."
    private static let routinePrefix = "maria.routine."
    private static let focusID = "maria.focus.end"

    private let center = UNUserNotificationCenter.current()
    /// Reschedules run one after another; a newer request makes the queued older ones obsolete.
    /// (Interleaved runs could re-add a reminder another run had just removed – a stale or doubled notification.)
    private var reminderWork: Task<Void, Never>?
    private var reminderGeneration = 0
    private var routineWork: Task<Void, Never>?
    private var routineGeneration = 0
    /// Bumped by every start and stop of a focus block, so a slow "schedule" can't outlive a "cancel".
    private var focusGeneration = 0

    func configure() {
        center.delegate = self
        let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: tr("In 10 minutes", "In 10 Minuten"), options: [],
                                          icon: UNNotificationActionIcon(systemImageName: "clock.arrow.circlepath"))
        let start = UNNotificationAction(identifier: Self.startAction, title: String(localized: "Start now"), options: [.foreground],
                                         icon: UNNotificationActionIcon(systemImageName: "play.fill"))
        let startBreak = UNNotificationAction(identifier: Self.startAction, title: tr("Start the break", "Pause starten"), options: [.foreground],
                                              icon: UNNotificationActionIcon(systemImageName: "cup.and.saucer.fill"))
        let startRoutine = UNNotificationAction(identifier: Self.routineAction, title: tr("Start", "Starten"), options: [.foreground],
                                                icon: UNNotificationActionIcon(systemImageName: "sunrise.fill"))
        // With previews hidden (locked screen, Settings → Notifications), only this neutral line shows.
        let hidden = tr("A reminder from Maria", "Eine Erinnerung von Maria")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.startCategory, actions: [start, snooze], intentIdentifiers: [],
                                   hiddenPreviewsBodyPlaceholder: hidden, options: []),
            UNNotificationCategory(identifier: Self.routineCategory, actions: [startRoutine, snooze], intentIdentifiers: [],
                                   hiddenPreviewsBodyPlaceholder: hidden, options: []),
            UNNotificationCategory(identifier: Self.focusCategory, actions: [startBreak, snooze], intentIdentifiers: [],
                                   hiddenPreviewsBodyPlaceholder: hidden, options: []),
        ])
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    /// The user said no to notifications for Maria (Settings shows how to turn them back on).
    func isDenied() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    /// Thread, Focus-filter criteria, ranking – the same for every notification of a kind. "Active" (not Time
    /// Sensitive): Maria has no Time Sensitive entitlement; the morning routine can ring as an alarm instead.
    private static func tag(_ content: UNMutableNotificationContent, as kind: MariaNotificationKind) {
        content.threadIdentifier = kind.threadIdentifier
        content.filterCriteria = kind.rawValue
        content.interruptionLevel = .active
        content.relevanceScore = kind.relevanceScore
    }

    /// A reminder as plain values – taken on the main actor right away, so a reminder deleted
    /// while notifications are being scheduled is never touched afterwards.
    struct ReminderPlan: Equatable {
        let id: UUID
        let title: String
        let practiceID: String
        let practiceTitle: String
        let weekdays: [Int]
        let hour: Int
        let minute: Int
        /// A prayer: the notification names neither the practice nor the reminder – faith content stays off the
        /// lock screen and the wrist. Computed from the practice's kind when the plans are made, never stored.
        var isPrivate: Bool = false
    }

    /// The enabled reminders as plain values. Call it synchronously, before handing the plans to a task.
    static func plans(for reminders: [Reminder], titles: [String: String]) -> [ReminderPlan] {
        let enabled = reminders.filter { !$0.isDeleted && $0.modelContext != nil && $0.isEnabled }
        let prayers = prayerIDs(for: enabled)
        return enabled.map {
            ReminderPlan(id: $0.uuid, title: $0.title, practiceID: $0.practiceExternalID,
                         practiceTitle: titles[$0.practiceExternalID] ?? "", weekdays: $0.weekdays, hour: $0.hour, minute: $0.minute,
                         isPrivate: prayers.contains($0.practiceExternalID))
        }
    }

    /// The ids of the prayers among the reminders' practices (only kind and id are read).
    private static func prayerIDs(for reminders: [Reminder]) -> Set<String> {
        let ids = Set(reminders.map(\.practiceExternalID).filter { !$0.isEmpty })
        guard !ids.isEmpty, let context = reminders.first(where: { $0.modelContext != nil })?.modelContext else { return [] }
        var descriptor = FetchDescriptor<Practice>()
        descriptor.propertiesToFetch = [\.externalID, \.kindRaw]
        var prayers = Set<String>()
        for practice in (try? context.fetch(descriptor)) ?? [] where ids.contains(practice.externalID) && practice.kind == .prayer {
            prayers.insert(practice.externalID)
        }
        return prayers
    }

    /// Title and body of a reminder. For a prayer the practice's name stays off the lock screen: the person's own
    /// reminder title if they typed one, else a generic one. Otherwise the practice – "… is ready when you are."
    static func reminderText(_ reminder: ReminderPlan) -> (title: String, body: String) {
        if reminder.isPrivate {
            let title = reminder.title.isEmpty ? tr("Time for your moment", "Zeit für deinen Moment") : reminder.title
            return (title, tr("A few minutes for yourself.", "Ein paar Minuten für dich."))
        }
        let practiceTitle = reminder.practiceTitle
        let title = reminder.title.isEmpty ? (practiceTitle.isEmpty ? String(localized: "Time for a pause") : practiceTitle) : reminder.title
        let body = practiceTitle.isEmpty
            ? String(localized: "A few minutes for yourself.")
            : tr("\(practiceTitle) is ready when you are.", "\(practiceTitle) wartet auf dich.")
        return (title, body)
    }

    func reschedule(_ plans: [ReminderPlan]) async {
        reminderGeneration += 1
        let generation = reminderGeneration
        let previous = reminderWork
        let work = Task { @MainActor in
            await previous?.value
            // A newer request is already queued: it will do the work.
            guard generation == self.reminderGeneration else { return }
            await self.apply(plans)
        }
        reminderWork = work
        await work.value
    }

    private func apply(_ plans: [ReminderPlan]) async {
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix("maria.reminder.") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard !plans.isEmpty else { return }
        _ = await requestAuthorization()
        for reminder in plans {
            let days = reminder.weekdays.isEmpty ? [0] : reminder.weekdays
            for day in days {
                var components = DateComponents()
                components.hour = reminder.hour
                components.minute = reminder.minute
                if day > 0 { components.weekday = day }
                let content = UNMutableNotificationContent()
                let text = Self.reminderText(reminder)
                content.title = text.title
                content.body = text.body
                content.sound = .default
                content.categoryIdentifier = Self.startCategory
                content.userInfo = ["practice": reminder.practiceID]
                Self.tag(content, as: .reminder)
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                let request = UNNotificationRequest(identifier: "maria.reminder.\(reminder.id.uuidString).\(day)", content: content, trigger: trigger)
                try? await center.add(request)
            }
        }
    }

    /// The morning routine's reminder: one repeating notification per chosen weekday (or one for every day) – or,
    /// with "As alarm" on this iPhone, an AlarmKit alarm instead (never both).
    func rescheduleRoutine(_ routine: Routine) async {
        routineGeneration += 1
        let generation = routineGeneration
        let previous = routineWork
        let work = Task { @MainActor in
            await previous?.value
            guard generation == self.routineGeneration else { return }
            await self.applyRoutine(routine)
        }
        routineWork = work
        await work.value
    }

    private func applyRoutine(_ routine: Routine) async {
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix(Self.routinePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        // The alarm is set (or taken away) first; while it rings for the routine, no notification is scheduled.
        // (AlarmKit refused it: the notification rings instead.)
        let alarmRings = await RoutineAlarm.apply(routine)
        guard !alarmRings else { return }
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
            Self.tag(content, as: .routine)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: "\(Self.routinePrefix)\(day)", content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    /// The routine started (from anywhere): its wake-up notifications already shown and a snoozed one still to come
    /// are taken away.
    func routineStarted() {
        center.getDeliveredNotifications { delivered in
            let ids = delivered.map(\.request.identifier).filter {
                $0.hasPrefix("maria.routine.") || $0.hasPrefix("maria.snooze.maria.routine.")
            }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        }
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier).filter { $0.hasPrefix("maria.snooze.maria.routine.") }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    func scheduleFocusEnd(at date: Date, practiceID: String, isLong: Bool) async {
        focusGeneration += 1
        let generation = focusGeneration
        removeFocusRequest()
        _ = await requestAuthorization()
        // The block was stopped (or restarted) while we waited for the permission.
        guard generation == focusGeneration else { return }
        let interval = date.timeIntervalSinceNow
        guard interval > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = isLong ? String(localized: "Time for a long break") : String(localized: "Time for a short break")
        content.body = isLong ? String(localized: "100 minutes of work done. 16 min Ultra-Rest + workout.") : String(localized: "50 minutes of work done. 8 min Ultra-Rest + workout.")
        content.sound = .default
        content.categoryIdentifier = Self.focusCategory
        content.userInfo = ["practice": practiceID]
        Self.tag(content, as: .focus)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.focusID, content: content, trigger: trigger))
        // Stopped while the request was being added: take it out again.
        if generation != focusGeneration { removeFocusRequest() }
    }

    /// True once the focus block's break call is queued – waits up to `timeout` for it (`FocusTimer.start` schedules
    /// it in a task; an intent that started the block returns only then, as the app may be suspended right after).
    func waitForFocusEnd(timeout: TimeInterval = 2) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let pending = await center.pendingNotificationRequests()
            if pending.contains(where: { $0.identifier == Self.focusID }) { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        } while Date() < deadline
        return false
    }

    func cancelFocus() {
        focusGeneration += 1
        removeFocusRequest()
    }

    private func removeFocusRequest() {
        // A break call put off with "in 10 minutes" belongs to the old block too.
        center.removePendingNotificationRequests(withIdentifiers: [Self.focusID, Self.snoozePrefix + Self.focusID])
    }

    /// The same notification once more in `snoozeMinutes` (replacing an earlier snooze of it). Nothing starts.
    nonisolated private static func snooze(_ request: UNNotificationRequest, center: UNUserNotificationCenter, completion: @escaping () -> Void) {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            completion()
            return
        }
        let original = request.identifier.hasPrefix(snoozePrefix) ? String(request.identifier.dropFirst(snoozePrefix.count)) : request.identifier
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(snoozeMinutes * 60), repeats: false)
        center.add(UNNotificationRequest(identifier: snoozePrefix + original, content: content, trigger: trigger)) { error in
            if let error { print("[Maria] Snooze failed: \(error)") }
            completion()
        }
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let category = notification.request.content.categoryIdentifier
        Task { @MainActor in
            let app = IntentBridge.app
            // The routine is already running: its wake-up call has nothing to add.
            if category == NotificationService.routineCategory, let routine = app?.routine, routine.phase == .running {
                completionHandler([])
                return
            }
            // A session is playing: no banner or sound over the guidance – the call waits in Notification Center.
            if app?.player?.isActive == true || app?.routine?.isActive == true {
                completionHandler([.list])
                return
            }
            completionHandler([.banner, .sound, .list])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let request = response.notification.request
        switch response.actionIdentifier {
        case UNNotificationDismissActionIdentifier:
            completionHandler()
        case NotificationService.snoozeAction:
            NotificationService.snooze(request, center: center, completion: completionHandler)
        default:
            // A tap on the notification, "Start now", "Start the break" or "Start".
            let practiceID = request.content.userInfo["practice"] as? String ?? ""
            let route = request.content.userInfo["route"] as? String ?? ""
            // Works even when the tap launched the app: RootView picks this up as soon as it appears.
            Task { @MainActor in
                if !practiceID.isEmpty {
                    IntentBridge.launch(practiceID: practiceID)
                } else if !route.isEmpty {
                    IntentBridge.launch(route: route)
                }
            }
            completionHandler()
        }
    }
}
