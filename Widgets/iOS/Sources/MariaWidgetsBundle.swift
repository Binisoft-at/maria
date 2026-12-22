import SwiftUI
import WidgetKit

/// Maria's widget extension: Home Screen and Lock Screen widgets, the Live Activity, and the Controls.
@main
struct MariaWidgetsBundle: WidgetBundle {
    init() {
        // The Live Activity draws its texts here too: follow the app's language from the start, also when no
        // widget's timeline provider has run yet in this process.
        WidgetSnapshotStore.read()?.adoptLanguageInExtension()
    }

    var body: some Widget {
        RitualWidget()
        RhythmWidget()
        MariaLiveActivityWidget()
        MorningRoutineControl()
        BreatheControl()
    }
}
