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
        let today = (try? context.fetch(descriptor)) ?? []
        let minutes = Int((today.reduce(0) { $0 + $1.durationSeconds } / 60).rounded())
        defaults.set([
            "app": "maria",
            "date": ISO8601DateFormatter().string(from: Date()),
            "mindfulMinutesToday": minutes,
            "sessionsToday": today.count,
        ] as [String: Any], forKey: "maria.summary")
    }
}
