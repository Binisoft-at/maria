import Foundation
import SwiftData
import MariaCore

/// Tiny cross-app summary in the shared Binisoft App Group (no internal schema is shared).
/// Other Binisoft apps (e.g. Theo) may read "maria.summary" to show mindful minutes.
@MainActor
enum SharedSummary {
    static func update(context: ModelContext) {
        guard let defaults = UserDefaults(suiteName: AppConfig.sharedAppGroup) else { return }
        let start = Calendar.current.startOfDay(for: Date())
        let descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate { $0.startedAt >= start })
        // The same rules as the Thalia exchange: completed sessions recorded in Maria count; sleep sounds (hours)
        // and routines (cold shower, plank …) are sessions but no mindful minutes.
        let today = ((try? context.fetch(descriptor)) ?? []).filter { log in
            MariaExchange.delivers(MariaExchangeSession(uuid: "", startedAt: log.startedAt, durationSeconds: log.durationSeconds,
                                                        kindRaw: log.kindRaw, completed: log.completed, sourceRaw: log.sourceRaw))
        }
        let seconds = today.filter { !MariaExchange.kindsWithoutMinutes.contains($0.kindRaw) }.reduce(0) { $0 + max(0, $1.durationSeconds) }
        let minutes = Int((seconds / 60).rounded())
        defaults.set([
            "app": "maria",
            "date": ISO8601DateFormatter().string(from: Date()),
            "mindfulMinutesToday": minutes,
            "sessionsToday": today.count,
        ] as [String: Any], forKey: "maria.summary")
    }
}
