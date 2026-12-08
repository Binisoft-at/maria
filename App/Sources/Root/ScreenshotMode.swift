#if DEBUG
import SwiftUI
import SwiftData
import MariaCore

/// Debug-only hooks for `scripts/ci/screenshots.sh`: `-MariaScreenshot <screen>` opens a screen,
/// `-MariaDemoData` fills the journal and library with realistic sample data. Never part of TestFlight builds.
enum ScreenshotMode {
    static var screen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-MariaScreenshot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var wantsDemoData: Bool { ProcessInfo.processInfo.arguments.contains("-MariaDemoData") }

    @MainActor
    static func prepare(app: AppModel, context: ModelContext) async {
        guard let screen else { return }
        if wantsDemoData { insertDemoData(context) }
        // Let the navigation stacks mount before pushing onto them.
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        func practice(_ id: String) -> Practice? { LibraryService.practice(externalID: id, in: context) }
        switch screen {
        case "today": app.tab = .today
        case "library": app.tab = .library
        case "detail":
            app.tab = .library
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if let p = practice("ultra-rest-short") { app.libraryPath.append(p) }
        case "detail-breathing":
            // 4-7-8 set to quick with four cycles – the way you'd do it between two meetings.
            BreathingStore.save(BreathingOptions(mode: .quick, cycles: [4]), for: "relax-478")
            app.tab = .library
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if let p = practice("relax-478") { app.libraryPath.append(p) }
        case "anchors": app.tab = .anchors
        case "journal": app.tab = .journal
        case "search": app.tab = .search
        case "import": app.sheet = .aiPrompt(.fromDocument)
        case "breathe": app.sheet = .breathe
        case "settings": app.sheet = .settings
        case "checkin": app.sheet = .checkIn
        case "checkin-result":
            app.sheet = .checkInPreset(CheckInAnswers(energy: 5, pleasantness: 2, mind: [.racing, .worried], body: [.tense, .shallowBreath], need: .calm, minutes: 5))
        case "player-ready":
            if let p = practice("ultra-rest-short") { app.play(p, context: context) }
        case "player":
            if let p = practice("ultra-rest-short") {
                app.play(p, context: context)
                app.player?.moodBefore = 3
                app.player?.begin()
            }
        case "player-breath":
            if let p = practice("box-breathing") {
                app.play(p, context: context)
                app.player?.begin()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                app.player?.jump(to: 1)
            }
        case "completion":
            if let p = practice("morning-arrival") {
                app.play(p, context: context)
                app.player?.debugShowCompletion()
            }
        default:
            break
        }
        signalReady(screen)
    }

    /// Tells `screenshots.sh` that the screen is open: it polls for this file in the app's data container.
    private static func signalReady(_ screen: String) {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try? Data(screen.utf8).write(to: documents.appendingPathComponent("screenshot-ready.txt"))
    }

    @MainActor
    static func insertDemoData(_ context: ModelContext) {
        let existing = (try? context.fetchCount(FetchDescriptor<SessionLog>())) ?? 0
        guard existing < 5 else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let plan: [(day: Int, hour: Int, id: String, minutes: Double, source: LogSource, before: Int, after: Int)] = [
            (0, 7, "morning-arrival", 10, .maria, 3, 4), (0, 11, "ultra-rest-short", 8.25, .maria, 2, 4),
            (1, 7, "coherent-breathing", 6, .maria, 3, 4), (1, 15, "ultra-rest-long", 16.25, .maria, 2, 3), (1, 22, "body-scan-sleep", 15, .maria, 2, 4),
            (2, 8, "", 20, .insightTimer, 3, 4), (2, 13, "ultra-rest-short", 8.25, .maria, 3, 4),
            (3, 7, "morning-arrival", 10, .maria, 3, 5), (3, 18, "physiological-sigh", 2, .watch, 2, 3),
            (4, 12, "ultra-rest-short", 8.25, .maria, 2, 4), (4, 21, "evening-gratitude", 5, .maria, 3, 5),
            (5, 7, "", 15, .calm, 3, 4), (6, 9, "box-breathing", 4, .maria, 2, 3), (6, 16, "ultra-rest-long", 16.25, .maria, 2, 4),
            (8, 7, "morning-arrival", 10, .maria, 3, 4), (9, 22, "relax-478", 5, .maria, 2, 4), (10, 12, "ultra-rest-short", 8.25, .maria, 3, 4),
            (12, 7, "", 12, .freestyle, 3, 4), (13, 15, "afternoon-lift", 3, .maria, 2, 4), (15, 8, "loving-kindness", 8, .maria, 3, 5),
            (16, 12, "ultra-rest-short", 8.25, .maria, 2, 3), (18, 7, "morning-arrival", 10, .maria, 3, 4), (20, 21, "serenity-prayer", 3, .maria, 3, 4),
        ]
        for item in plan {
            guard let day = calendar.date(byAdding: .day, value: -item.day, to: today),
                  let start = calendar.date(bySettingHour: item.hour, minute: 10, second: 0, of: day),
                  start < Date() else { continue }
            let practice = item.id.isEmpty ? nil : LibraryService.practice(externalID: item.id, in: context)
            let kind = practice?.kind ?? .meditation
            let title = practice?.title ?? "\(kind.title) · \(item.source.title)"
            context.insert(SessionLog(startedAt: start, durationSeconds: item.minutes * 60, title: title, kind: kind, source: item.source, practiceExternalID: item.id, plannedSeconds: item.minutes * 60, moodBefore: item.before, moodAfter: item.after, note: item.day == 1 ? "Felt the shoulders drop for the first time today." : ""))
            if let practice {
                practice.playCount += 1
                practice.totalPlayedSeconds += item.minutes * 60
                practice.lastPlayedAt = max(practice.lastPlayedAt ?? .distantPast, start)
            }
        }
        for id in ["ultra-rest-short", "coherent-breathing", "body-scan-sleep", "evening-gratitude"] {
            LibraryService.practice(externalID: id, in: context)?.isFavorite = true
        }
        LibraryService.practice(externalID: "loving-kindness", in: context)?.plannedAt = calendar.date(bySettingHour: 20, minute: 30, second: 0, of: Date())
        LibraryService.practice(externalID: "ultra-rest-long", in: context)?.isPinned = true
        try? context.save()
    }
}
#endif
