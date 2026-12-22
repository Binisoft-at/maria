import SwiftUI
import WidgetKit
import MariaCore

/// "Morning routine": the streak, the seal once the morning routine is done, how long – one tap starts it (Home Screen,
/// Lock Screen, StandBy). The medium size lists your prayers or incantations, each its own link. Without a morning
/// routine it is a calm invitation to breathe, with Maria.
struct RitualWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "maria.ritual", provider: SnapshotProvider(kind: .ritual)) { entry in
            RitualWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Morning Routine")
        .description("Your streak and whether the morning routine is done – one tap starts it.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// "Rhythm": today's mindful minutes against your goal and the days in a row.
struct RhythmWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "maria.rhythm", provider: SnapshotProvider(kind: .rhythm)) { entry in
            RhythmWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Mindful Minutes")
        .description("Today's minutes, your goal and your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct RitualWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SnapshotEntry

    var body: some View {
        RitualWidgetView(snapshot: entry.snapshot, date: entry.date, family: family, accented: renderingMode != .fullColor)
            .widgetURL(RitualWidgetView.url(for: entry.snapshot, on: entry.date))
            .environment(\.locale, entry.snapshot.locale)
            .containerBackground(for: .widget) {
                if family.isAccessory {
                    Color.clear
                } else if entry.snapshot.morning == nil {
                    // The breathing invitation: the calm surface of buddy design v1.0.
                    WidgetCalmSurface()
                } else {
                    WidgetSunrise()
                }
            }
    }
}

struct RhythmWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SnapshotEntry

    var body: some View {
        RhythmWidgetView(snapshot: entry.snapshot, date: entry.date, family: family, accented: renderingMode != .fullColor)
            // Small: the journal with today's entries; on the Lock Screen a glance leads to a breath.
            .widgetURL(family.isAccessory ? MariaDeepLink.breathe : MariaDeepLink.journal)
            .environment(\.locale, entry.snapshot.locale)
            .containerBackground(for: .widget) {
                if family.isAccessory {
                    Color.clear
                } else {
                    WidgetPaletteSurface(palette: .stillwater)
                }
            }
    }
}

extension WidgetFamily {
    /// Lock Screen (and watch) families: one tint, no background of our own.
    var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: return true
        default: return false
        }
    }
}
