#if os(iOS)
import SwiftUI
import UIKit
import MariaCore

/// "As alarm" for the morning routine's reminder (iPhone): the reminder rings like a Clock alarm – through Silent
/// mode and Focus – and its "Routine" button starts the routine. Goes right below the reminder section of the
/// routine editor; shows nothing while the reminder is off.
struct RoutineAlarmSection: View {
    /// The reminder as edited right now (the editor's draft).
    let reminder: RoutineReminder

    @State private var isOn = RoutineAlarm.isEnabled
    @State private var isDenied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        if reminder.isEnabled && RoutineAlarm.isSupported {
            Section {
                Toggle(isOn: Binding(get: { isOn }, set: { switchTo($0) })) {
                    Label { Text(verbatim: tr("As alarm", "Als Wecker")) } icon: { Image(systemName: "alarm") }
                }
                if isDenied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Label { Text(verbatim: tr("Allow alarms in Settings", "Wecker in den Einstellungen erlauben")) } icon: {
                            Image(systemName: "gear")
                        }
                    }
                }
            } footer: {
                Text(verbatim: footer)
            }
            .onAppear { refresh() }
        }
    }

    private var footer: String {
        if isDenied {
            return tr("Maria may not set alarms – the reminder comes as a notification until you allow it.",
                      "Maria darf keine Wecker stellen – bis du es erlaubst, kommt die Erinnerung als Mitteilung.")
        }
        let time = Calendar.current.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: Date())?
            .formatted(date: .omitted, time: .shortened) ?? ""
        return isOn
            ? tr("Rings at \(time) like an alarm – even in Silent mode and Focus. “Routine” starts it right away.",
                 "Klingelt um \(time) wie ein Wecker – auch im Lautlos-Modus und im Fokus. „Routine“ startet sie sofort.")
            : tr("Ring like an alarm instead of a notification – even in Silent mode and Focus.",
                 "Wie ein Wecker klingeln statt einer Mitteilung – auch im Lautlos-Modus und im Fokus.")
    }

    private func refresh() {
        isOn = RoutineAlarm.isEnabled
        isDenied = isOn && RoutineAlarm.isDenied
    }

    private func switchTo(_ on: Bool) {
        isOn = on
        Haptics.play(.selection)
        Task { @MainActor in
            if on {
                let allowed = await RoutineAlarm.requestAuthorization()
                isDenied = !allowed
            } else {
                isDenied = false
            }
            RoutineAlarm.isEnabled = on
            // Alarm or notification – exactly one of them, for the routine as it is saved.
            await NotificationService.shared.rescheduleRoutine(RoutineStore.shared.morning)
        }
    }
}
#endif
