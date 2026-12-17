import SwiftUI
import WidgetKit

/// Maria's widget extension: Home Screen and Lock Screen widgets, the Live Activity, and the Controls.
@main
struct MariaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RitualWidget()
        RhythmWidget()
        MariaLiveActivityWidget()
        MorningRoutineControl()
        BreatheControl()
    }
}
