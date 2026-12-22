import SwiftUI
import WidgetKit
import MariaCore

/// Maria's complications and Smart Stack widgets. They read the snapshot the watch app writes into the shared keychain group
/// (`WatchWidgetSnapshot`, merged with what the iPhone sent) – no store of their own.
/// (Not named like the module `MariaWatchWidgets`, so module-qualified names stay unambiguous.)
@main
struct MariaWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RoutineComplication()
        MinutesComplication()
        BreatheComplication()
    }
}

/// The morning routine: sunrise until it's done, then the seal – with the days in a row.
struct RoutineComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "maria.watch.routine", provider: WatchSnapshotProvider(kind: .ritual)) { entry in
            RoutineComplicationView(entry: entry)
                .widgetURL(WatchComplicationLink.routine(for: entry.snapshot, on: entry.date))
                .environment(\.locale, entry.snapshot.locale)
                .containerBackground(for: .widget) { WatchComplicationSurface(colors: WatchComplicationInk.sunrise) }
        }
        .configurationDisplayName("Morning Routine")
        .description("Your streak and whether the morning routine is done.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}

/// Today's mindful minutes against the watch's goal.
struct MinutesComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "maria.watch.minutes", provider: WatchSnapshotProvider(kind: .rhythm)) { entry in
            MinutesComplicationView(entry: entry)
                .widgetURL(MariaDeepLink.watchHome)
                .environment(\.locale, entry.snapshot.locale)
                .containerBackground(for: .widget) { WatchComplicationSurface(colors: WatchComplicationInk.stillwater) }
        }
        .configurationDisplayName("Mindful Minutes")
        .description("Today's minutes, your goal and your streak.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}

/// One tap to a breath.
struct BreatheComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "maria.watch.breathe", provider: WatchSnapshotProvider(kind: nil)) { entry in
            BreatheComplicationView(entry: entry)
                .widgetURL(MariaDeepLink.breathe)
                .environment(\.locale, entry.snapshot.locale)
                .containerBackground(for: .widget) { WatchComplicationSurface(colors: WatchComplicationInk.ocean) }
        }
        .configurationDisplayName("Breathe")
        .description("One tap to a quiet minute of breath.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}

struct WatchSnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    var relevance: TimelineEntryRelevance?
}

/// Reads the snapshot and lays out the next day (midnight, the moments of the day, the morning window) – the views
/// work out "done today" and the streak for each entry's date. `kind` nil: one entry, no relevance (a launcher).
struct WatchSnapshotProvider: TimelineProvider {
    var kind: WidgetSchedule.Kind?

    func placeholder(in context: Context) -> WatchSnapshotEntry {
        WatchSnapshotEntry(date: Date(), snapshot: .preview())
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchSnapshotEntry) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.read() ?? (context.isPreview ? .preview(now: now) : WidgetSnapshot())
        snapshot.adoptLanguageInExtension()
        completion(entry(snapshot, at: now))
    }

    func getTimeline(in context: Context, completion: @escaping (WidgetKit.Timeline<WatchSnapshotEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.read() ?? WidgetSnapshot()
        snapshot.adoptLanguageInExtension()
        guard kind != nil else {
            completion(WidgetKit.Timeline(entries: [entry(snapshot, at: now)], policy: .never))
            return
        }
        let entries = WidgetSchedule.dates(from: now, snapshot: snapshot).map { entry(snapshot, at: $0) }
        completion(WidgetKit.Timeline(entries: entries, policy: .atEnd))
    }

    private func entry(_ snapshot: WidgetSnapshot, at date: Date) -> WatchSnapshotEntry {
        guard let kind else { return WatchSnapshotEntry(date: date, snapshot: snapshot, relevance: nil) }
        let relevance = WidgetSchedule.relevance(kind, snapshot: snapshot, at: date)
        return WatchSnapshotEntry(date: date, snapshot: snapshot,
                                  relevance: TimelineEntryRelevance(score: relevance.score, duration: relevance.duration))
    }
}
