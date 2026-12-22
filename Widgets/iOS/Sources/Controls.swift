import SwiftUI
import WidgetKit
import AppIntents

/// Control Center, Lock Screen and the Action button: start the morning routine with one press.
struct MorningRoutineControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "maria.control.routine") {
            ControlWidgetButton(action: OpenMorningRoutineIntent()) {
                Label("Morning Routine", systemImage: "sunrise.fill")
            }
        }
        .displayName("Morning Routine")
        .description("Starts your morning routine in Maria.")
    }
}

/// Control Center, Lock Screen and the Action button: straight to Maria's breathing.
struct BreatheControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "maria.control.breathe") {
            ControlWidgetButton(action: OpenBreatheIntent()) {
                Label("Breathe", systemImage: "wind")
            }
        }
        .displayName("Breathe")
        .description("Opens Maria's breathing.")
    }
}
