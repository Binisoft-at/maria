import Foundation
import MariaCore
#if os(iOS) && canImport(AlarmKit)
import AlarmKit
import AppIntents
import SwiftUI
#endif

/// The morning routine as a real alarm (AlarmKit, iPhone): it rings through Silent mode and Focus like the Clock
/// app's alarms, and its "Routine" button opens Maria straight into the routine. Turned on per device ("As alarm" in
/// the routine editor, UserDefaults – never iCloud); time and weekdays are the routine reminder's.
///
/// While the alarm is on, the routine's notification is not scheduled (`replacesNotification`) – the two never ring
/// together. Everywhere else (the Mac, no permission) this does nothing and the notification stays.
@MainActor
enum RoutineAlarm {
    /// "As alarm" is switched on on this device.
    nonisolated static let enabledKey = "routine.alarm.enabled"
    /// The alarm scheduled last (its id) and what it was scheduled for – an unchanged routine isn't scheduled again.
    private static let alarmIDKey = "routine.alarm.id"
    private static let signatureKey = "routine.alarm.signature"

    /// The device can ring alarms for apps.
    nonisolated static var isSupported: Bool {
        #if os(iOS) && canImport(AlarmKit)
        return true
        #else
        return false
        #endif
    }

    nonisolated static var isEnabled: Bool {
        get { isSupported && UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// The alarm rings instead of the notification: switched on and allowed.
    static var replacesNotification: Bool {
        isEnabled && isAuthorized
    }

    static var isAuthorized: Bool {
        #if os(iOS) && canImport(AlarmKit)
        return AlarmManager.shared.authorizationState == .authorized
        #else
        return false
        #endif
    }

    /// The user said no (Settings → Apps → Maria → Alarms brings it back).
    static var isDenied: Bool {
        #if os(iOS) && canImport(AlarmKit)
        return AlarmManager.shared.authorizationState == .denied
        #else
        return false
        #endif
    }

    /// Asks for permission if it wasn't asked yet; true when alarms are allowed.
    static func requestAuthorization() async -> Bool {
        #if os(iOS) && canImport(AlarmKit)
        switch AlarmManager.shared.authorizationState {
        case .authorized: return true
        case .denied: return false
        default:
            do {
                return try await AlarmManager.shared.requestAuthorization() == .authorized
            } catch {
                print("[Maria] Alarm permission failed: \(error)")
                return false
            }
        }
        #else
        return false
        #endif
    }

    /// Sets the alarm for the routine's reminder – or takes it away (reminder off, "As alarm" off, no permission).
    /// True when the alarm is set and rings for the routine. Called by `NotificationService.rescheduleRoutine`, which
    /// schedules the notification only when this returns false – also when AlarmKit refused the alarm.
    @discardableResult
    static func apply(_ routine: Routine) async -> Bool {
        #if os(iOS) && canImport(AlarmKit)
        let reminder = routine.reminder
        let wanted = replacesNotification && reminder.isEnabled && !routine.activeSteps.isEmpty
        guard wanted else {
            // AlarmKit is only touched on a device that ever used "As alarm".
            if isEnabled || UserDefaults.standard.string(forKey: alarmIDKey) != nil { cancelAll() }
            return false
        }
        let title = routine.displayTitle
        let signature = "\(reminder.hour):\(reminder.minute)|\(reminder.weekdays.map(String.init).joined(separator: ","))|\(title)|\(AppLanguage.current.rawValue)"
        let scheduled = (try? AlarmManager.shared.alarms) ?? []
        if UserDefaults.standard.string(forKey: signatureKey) == signature,
           let stored = UserDefaults.standard.string(forKey: alarmIDKey),
           scheduled.contains(where: { $0.id.uuidString == stored }) {
            return true
        }
        cancelAll()
        do {
            let id = UUID()
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration(reminder: reminder, title: title))
            UserDefaults.standard.set(id.uuidString, forKey: alarmIDKey)
            UserDefaults.standard.set(signature, forKey: signatureKey)
            return true
        } catch {
            print("[Maria] Routine alarm not set: \(error)")
            UserDefaults.standard.removeObject(forKey: signatureKey)
            return false
        }
        #else
        return false
        #endif
    }

    #if os(iOS) && canImport(AlarmKit)
    /// Maria only ever sets the routine alarm – every alarm of the app is it (an old id included).
    private static func cancelAll() {
        let scheduled = (try? AlarmManager.shared.alarms) ?? []
        for alarm in scheduled {
            try? AlarmManager.shared.cancel(id: alarm.id)
        }
        UserDefaults.standard.removeObject(forKey: alarmIDKey)
        UserDefaults.standard.removeObject(forKey: signatureKey)
    }

    private static func configuration(reminder: RoutineReminder, title: String) -> AlarmManager.AlarmConfiguration<RoutineAlarmData> {
        let allDays: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        let days = reminder.weekdays.isEmpty ? allDays : reminder.weekdays.compactMap { day in
            (1...7).contains(day) ? allDays[day - 1] : nil
        }
        let time = Alarm.Schedule.Relative.Time(hour: reminder.hour, minute: reminder.minute)
        let schedule = Alarm.Schedule.relative(Alarm.Schedule.Relative(time: time, repeats: .weekly(days)))
        let stop = AlarmButton(text: "\(tr("Stop", "Stopp"))", textColor: .white, systemImageName: "stop.fill")
        let start = AlarmButton(text: "\(tr("Routine", "Routine"))", textColor: .white, systemImageName: "sunrise.fill")
        let alert = AlarmPresentation.Alert(title: "\(title)", stopButton: stop, secondaryButton: start, secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes<RoutineAlarmData>(presentation: AlarmPresentation(alert: alert), metadata: RoutineAlarmData(),
                                                           tintColor: Color.orange)
        return AlarmManager.AlarmConfiguration<RoutineAlarmData>(countdownDuration: nil, schedule: schedule, attributes: attributes,
                                                                 stopIntent: nil, secondaryIntent: StartRoutineFromAlarmIntent())
    }
    #endif
}

#if os(iOS) && canImport(AlarmKit)
/// Nothing beyond the alarm itself.
struct RoutineAlarmData: AlarmMetadata {}

/// The alarm's "Routine" button: opens Maria straight into the morning routine.
struct StartRoutineFromAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Morning Routine"
    static let openAppWhenRun: Bool = true
    static let isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.launch(route: "routine")
        return .result()
    }
}
#endif
