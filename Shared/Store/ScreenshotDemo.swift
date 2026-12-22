#if DEBUG
import Foundation
import SwiftData
import MariaCore

/// Debug-only sample data for the screenshot runs of the iPhone (`App/Sources/Root/ScreenshotMode.swift`) and the
/// watch (`Watch/Sources/WatchScreenshotMode.swift`). Never part of TestFlight builds; only made-up content.
enum ScreenshotDemo {
    /// The default morning routine with a prayer and affirmations filled in, as someone would set it up.
    @MainActor
    static func fillRoutine() {
        var routine = RoutineStore.shared.morning
        if let i = routine.steps.firstIndex(where: { $0.id == "prayer" }), routine.steps[i].prayer.parts.isEmpty {
            routine.steps[i].prayer.parts = PrayerText.parts(from: tr(
                "[Standing]\n# Gratitude\nThank you for this new day,\nfor rest in the night and breath in the morning.\n\n# Asking\nGive me a clear head and a kind heart\nfor everyone I meet today.\n\n[Kneeling]\n# Silence\nI am here. I listen.\n\n[Standing]\n# Blessing\nBless this day and all that it brings.",
                "[Stehen]\n# Dank\nDanke für diesen neuen Tag,\nfür die Ruhe der Nacht und den Atem am Morgen.\n\n# Bitte\nGib mir einen klaren Kopf und ein gütiges Herz\nfür alle, denen ich heute begegne.\n\n[Knien]\n# Stille\nIch bin da. Ich höre.\n\n[Stehen]\n# Segen\nSegne diesen Tag und alles, was er bringt."))
            if routine.steps[i].prayer.parts.count > 2 { routine.steps[i].prayer.parts[2].spoken = false }
        }
        // New routines start with these two switched off (nothing to play yet) – the demo has content, so on.
        if let i = routine.steps.firstIndex(where: { $0.id == "prayer" }) { routine.steps[i].isEnabled = true }
        if let i = routine.steps.firstIndex(where: { $0.id == "incantations" }), routine.steps[i].affirmations.isEmpty {
            routine.steps[i].affirmations.text = tr(
                "I am strong, I am clear, I am ready.\nToday I choose courage over comfort.\nEvery breath gives me energy.\nI make this day count.",
                "Ich bin stark, ich bin klar, ich bin bereit.\nHeute wähle ich Mut statt Bequemlichkeit.\nJeder Atemzug gibt mir Energie.\nDieser Tag zählt.")
            routine.steps[i].affirmations.repeats = 3
            routine.steps[i].music = RoutineMusic(source: .soundscape, value: Soundscape.drone.rawValue, volume: 0.45)
        }
        if let i = routine.steps.firstIndex(where: { $0.id == "incantations" }) { routine.steps[i].isEnabled = true }
        RoutineStore.shared.save(routine)
    }

    /// Two made-up prayers in the prayer list (real prayers are only ever imported by the user).
    @MainActor
    static func fillPrayers() {
        guard RoutineStore.shared.prayers.isEmpty else { return }
        let text = tr("""
            == Morning prayer ==
            > At dawn · gratitude

            # Preparation (30 s)
            Sit up, breathe calmly three times.

            [Standing]
            # Opening
            This morning is a gift. I begin it with thanks.

            [Bowing]
            # Bow
            3× Small before the great.

            [Standing]
            # Rising
            Thank you for breath, for health and for love.

            [Sitting]
            # Closing
            Peace to everyone I meet today.

            == Evening prayer ==
            > After sunset · letting go

            [Standing]
            # Opening
            The day is done. What is unfinished may rest.

            [Sitting]
            # Release
            3× I let go of what I can’t change.
            """, """
            == Morgengebet ==
            > Morgendämmerung · Dankbarkeit

            # Vorbereitung (30 s)
            Setz dich aufrecht hin, atme dreimal ruhig.

            [Stehen]
            # Beginn
            Dieser Morgen ist ein Geschenk. Ich beginne ihn mit Dank.

            [Verbeugung]
            # Verbeugen
            3× Klein vor dem Großen.

            [Stehen]
            # Aufrichten
            Dank für Atem, Gesundheit und Liebe.

            [Sitzen]
            # Abschluss
            Friede allen, denen ich heute begegne.

            == Abendgebet ==
            > Nach Sonnenuntergang · Loslassen

            [Stehen]
            # Beginn
            Der Tag ist vorbei. Was unvollendet ist, darf ruhen.

            [Sitzen]
            # Loslassen
            3× Ich lasse los, was ich nicht ändern kann.
            """)
        RoutineStore.shared.importPrayers(PrayerText.prayers(from: text))
    }

    /// Made-up incantations (spoken affirmations, no recording – real recordings are only ever imported by the user).
    @MainActor
    static func fillIncantations() {
        guard RoutineStore.shared.incantations.isEmpty else { return }
        let samples: [(String, String, String, String)] = [
            ("Evening", "Abend", "Today was enough.\nI let the day go.\nI rest well.", "Der Tag war genug.\nIch lasse ihn los.\nIch ruhe gut."),
            ("Focus", "Fokus", "One thing at a time.\nI am clear and calm.", "Eins nach dem anderen.\nIch bin klar und ruhig."),
            ("Sport", "Sport", "I move with power.\nI enjoy the game.", "Ich bewege mich mit Kraft.\nIch genieße das Spiel."),
        ]
        var list: [Routine] = []
        for (en, de, textEN, textDE) in samples {
            var incantation = Routine.incantation(title: tr(en, de))
            incantation.steps[0].affirmations.text = tr(textEN, textDE)
            incantation.steps[0].affirmations.repeats = 2
            list.append(incantation)
        }
        RoutineStore.shared.saveIncantations(list)
    }

    /// Tells `screenshots.sh` that the screen is open: it polls for this file in the app's data container.
    static func signalReady(_ screen: String) {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try? Data(screen.utf8).write(to: documents.appendingPathComponent("screenshot-ready.txt"))
    }

    /// Set while an empty-state shot (a first visit, a return after a pause, an empty journal) has taken demo
    /// sessions out of the local screenshot store: the next shot with demo data starts the demo journal over, whole.
    static let journalTrimmedKey = "screenshot.demoJournalTrimmed"

    @MainActor
    static func insertLogs(_ context: ModelContext) {
        if UserDefaults.standard.bool(forKey: journalTrimmedKey) {
            deleteLogs(context, since: nil)
            resetPracticeUse(context)
            UserDefaults.standard.removeObject(forKey: journalTrimmedKey)
        }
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
        // Eleven mornings in a row with the routine – a streak for the Today card and the summary.
        let routine = RoutineStore.shared.morning
        for day in 1...11 {
            guard let date = calendar.date(byAdding: .day, value: -day, to: today),
                  let start = calendar.date(bySettingHour: 6, minute: 35 + day % 4 * 5, second: 0, of: date) else { continue }
            let seconds = 1_320 + Double(day % 5) * 70
            context.insert(SessionLog(startedAt: start, durationSeconds: seconds, title: routine.displayTitle, kind: .routine, source: .maria,
                                      practiceExternalID: routine.logID, plannedSeconds: routine.estimatedSeconds, moodAfter: day % 3 == 0 ? 4 : 5))
        }
        for id in ["ultra-rest-short", "coherent-breathing", "body-scan-sleep", "evening-gratitude"] {
            LibraryService.practice(externalID: id, in: context)?.isFavorite = true
        }
        LibraryService.practice(externalID: "loving-kindness", in: context)?.plannedAt = calendar.date(bySettingHour: 20, minute: 30, second: 0, of: Date())
        LibraryService.practice(externalID: "ultra-rest-long", in: context)?.isPinned = true
        try? context.save()
    }

    /// Empty-state shots: takes the sessions out of the local screenshot store – all of them, or those from `start` on
    /// (a pause before today) – and what the practices remember of them. Never used outside screenshot runs (their
    /// store is local, without CloudKit). The next `insertLogs` puts the demo journal back.
    @MainActor
    static func removeLogs(_ context: ModelContext, since start: Date? = nil) {
        // Only ever the local screenshot store (no CloudKit) – never a real journal.
        guard MariaStore.isScreenshotRun else { return }
        deleteLogs(context, since: start)
        if let start {
            // The practices played after `start` were last played before it (or never).
            let remaining = (try? context.fetch(FetchDescriptor<SessionLog>())) ?? []
            var lastPlayed: [String: Date] = [:]
            for log in remaining where !log.practiceExternalID.isEmpty {
                lastPlayed[log.practiceExternalID] = max(lastPlayed[log.practiceExternalID] ?? .distantPast, log.startedAt)
            }
            for practice in (try? context.fetch(FetchDescriptor<Practice>())) ?? [] {
                if let last = practice.lastPlayedAt, last >= start {
                    practice.lastPlayedAt = lastPlayed[practice.externalID]
                }
            }
        } else {
            resetPracticeUse(context)
        }
        try? context.save()
        UserDefaults.standard.set(true, forKey: journalTrimmedKey)
    }

    /// A first visit: no prayers or incantations of your own, the morning routine as it comes.
    @MainActor
    static func clearRituals() {
        RoutineStore.shared.savePrayers([])
        RoutineStore.shared.saveIncantations([])
        RoutineStore.shared.save(Routine.morning)
    }

    @MainActor
    private static func deleteLogs(_ context: ModelContext, since start: Date?) {
        let descriptor: FetchDescriptor<SessionLog>
        if let start {
            descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate<SessionLog> { $0.startedAt >= start })
        } else {
            descriptor = FetchDescriptor<SessionLog>()
        }
        for log in (try? context.fetch(descriptor)) ?? [] {
            context.delete(log)
        }
        try? context.save()
    }

    /// Plays, favourites, pins and plans back to a fresh library (the demo journal sets them again).
    @MainActor
    private static func resetPracticeUse(_ context: ModelContext) {
        for practice in (try? context.fetch(FetchDescriptor<Practice>())) ?? [] {
            practice.playCount = 0
            practice.totalPlayedSeconds = 0
            practice.lastPlayedAt = nil
            practice.isFavorite = false
            practice.isPinned = false
            practice.plannedAt = nil
        }
        try? context.save()
    }

    /// The made-up prayers of `fillPrayers` on the days before, each around its own time (the first in the early
    /// morning, the second in the evening) – so the watch learns their usual hours and offers one "around now".
    /// Call after `fillPrayers`.
    @MainActor
    static func insertPrayerLogs(_ context: ModelContext) {
        let prayers = RoutineStore.shared.prayers
        guard !prayers.isEmpty else { return }
        let ids = prayers.map(\.logID)
        let descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate<SessionLog> { ids.contains($0.practiceExternalID) })
        guard ((try? context.fetchCount(descriptor)) ?? 0) == 0 else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let times = [(hour: 6, minute: 20), (hour: 19, minute: 15)]
        for (prayer, time) in zip(prayers, times) {
            for day in 1...6 {
                guard let date = calendar.date(byAdding: .day, value: -day, to: today),
                      let start = calendar.date(bySettingHour: time.hour, minute: time.minute + day % 3 * 5, second: 0, of: date) else { continue }
                context.insert(SessionLog(startedAt: start, durationSeconds: prayer.estimatedSeconds, title: prayer.displayTitle,
                                          kind: prayer.logKind, source: .watch, practiceExternalID: prayer.logID,
                                          plannedSeconds: prayer.estimatedSeconds))
            }
        }
        try? context.save()
    }
}
#endif
