import WidgetKit
import Foundation
import MariaCore

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    var relevance: TimelineEntryRelevance?
}

/// Reads the snapshot the app wrote and lays out the next day: an entry now, at midnight, at every moment of the day
/// and around the morning routine – the views work out "done today" and the streak for each entry's date.
struct SnapshotProvider: TimelineProvider {
    var kind: WidgetSchedule.Kind

    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .preview())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let now = Date()
        // The widget gallery shows something real-looking before the app has written anything.
        let snapshot = WidgetSnapshotStore.read() ?? (context.isPreview ? .preview(now: now) : WidgetSnapshot())
        snapshot.adoptLanguageInExtension()
        completion(entry(snapshot, at: now))
    }

    func getTimeline(in context: Context, completion: @escaping (WidgetKit.Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.read() ?? WidgetSnapshot()
        snapshot.adoptLanguageInExtension()
        let entries = WidgetSchedule.dates(from: now, snapshot: snapshot).map { entry(snapshot, at: $0) }
        completion(WidgetKit.Timeline(entries: entries, policy: .atEnd))
    }

    private func entry(_ snapshot: WidgetSnapshot, at date: Date) -> SnapshotEntry {
        let relevance = WidgetSchedule.relevance(kind, snapshot: snapshot, at: date)
        return SnapshotEntry(date: date, snapshot: snapshot,
                             relevance: TimelineEntryRelevance(score: relevance.score, duration: relevance.duration))
    }
}
