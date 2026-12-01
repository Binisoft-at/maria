import Foundation
import SwiftData
import MariaCore

/// One finished (or logged) session in the journal.
@Model
final class SessionLog {
    var uuid: UUID = UUID()
    var startedAt: Date = Date()
    var durationSeconds: Double = 0
    var plannedSeconds: Double = 0
    var title: String = ""
    var practiceExternalID: String = ""
    var kindRaw: String = "meditation"
    var sourceRaw: String = "maria"
    var moodBefore: Int = 0
    var moodAfter: Int = 0
    var note: String = ""
    var completed: Bool = true
    var deviceName: String = ""
    var createdAt: Date = Date()

    init(startedAt: Date, durationSeconds: Double, title: String, kind: PracticeKind, source: LogSource, practiceExternalID: String = "", plannedSeconds: Double = 0, moodBefore: Int = 0, moodAfter: Int = 0, note: String = "", completed: Bool = true, deviceName: String = "") {
        self.uuid = UUID()
        self.startedAt = startedAt
        self.durationSeconds = durationSeconds
        self.title = title
        self.kindRaw = kind.rawValue
        self.sourceRaw = source.rawValue
        self.practiceExternalID = practiceExternalID
        self.plannedSeconds = plannedSeconds
        self.moodBefore = moodBefore
        self.moodAfter = moodAfter
        self.note = note
        self.completed = completed
        self.deviceName = deviceName
        self.createdAt = Date()
    }

    var kind: PracticeKind {
        get { PracticeKind(rawValue: kindRaw) ?? .meditation }
        set { kindRaw = newValue.rawValue }
    }

    var source: LogSource {
        get { LogSource(rawValue: sourceRaw) ?? .other }
        set { sourceRaw = newValue.rawValue }
    }

    var endedAt: Date { startedAt.addingTimeInterval(durationSeconds) }

    var moodDelta: Int? {
        guard moodBefore > 0, moodAfter > 0 else { return nil }
        return moodAfter - moodBefore
    }

    var spec: LogSpec {
        LogSpec(date: startedAt, duration: durationSeconds, title: title, kind: kind, practiceID: practiceExternalID, moodBefore: moodBefore, moodAfter: moodAfter, note: note, source: source)
    }
}
