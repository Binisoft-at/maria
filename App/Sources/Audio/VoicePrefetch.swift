#if os(iOS)
import SwiftData
import UIKit
import MariaCore

/// Use a practice once – on this iPhone, the watch, an iPad or the Mac – and its voice is here for offline use
/// (and goes on to the watch). Looks at the practices of recent journal entries and generates the ElevenLabs clips
/// this iPhone doesn't have yet, one at a time in the background. Clips are stored by their text, voice and style,
/// so nothing is generated twice – only sentences you edited.
@MainActor
enum VoicePrefetch {
    private static var running = false
    /// Practices used in this many days count as "used".
    static let days = 45
    static let maxPractices = 30

    static func run(app: AppModel, context: ModelContext) async {
        let voice = app.voice
        guard !running, voice.usesElevenLabs, UIDevice.current.userInterfaceIdiom == .phone, !MariaStore.isScreenshotRun else { return }
        running = true
        defer { running = false }

        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let descriptor = FetchDescriptor<SessionLog>(
            predicate: #Predicate { $0.startedAt >= cutoff },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        let logs = (try? context.fetch(descriptor)) ?? []
        var seen = Set<String>()
        var ids: [String] = []
        for log in logs where !log.practiceExternalID.isEmpty && seen.insert(log.practiceExternalID).inserted {
            ids.append(log.practiceExternalID)
            if ids.count >= maxPractices { break }
        }

        var generated = false
        for id in ids {
            // A session is starting or running: it gets ElevenLabs to itself.
            guard !Task.isCancelled, app.player == nil, app.routine == nil else { break }
            guard let practice = LibraryService.practice(externalID: id, in: context) else { continue }
            let spec = BreathingStore.apply(to: practice.spec)
            let items = PlayerModel.speechItems(Timeline(spec: spec), style: spec.style)
            guard let voiceID = PlayerModel.startVoiceID(for: spec, voice: voice),
                  !voice.missingClips(items, voiceID: voiceID).isEmpty else { continue }
            let result = await voice.prepare(items, voiceID: voiceID, parallel: 1) { _ in }
            generated = true
            // Offline, quota used up or key rejected: try again next time.
            if result.failed > 0 { break }
        }
        // The morning routine's lines (time, breathing cues, prayer, affirmations) and the prayers you used – here
        // and, sent on, on the watch. Only what is missing: an edited prayer or affirmation regenerates just that line.
        if !Task.isCancelled, app.player == nil, app.routine == nil, let voiceID = voice.setup.voiceID(forPracticeVoice: "") {
            let store = RoutineStore.shared
            var items = RoutinePhrases.items(for: store.resolved(store.morning))
            for prayer in store.prayers where seen.contains(prayer.logID) {
                items += RoutinePhrases.items(for: prayer)
            }
            var unique = Set<String>()
            // The same words come back in every cycle of a prayer – one clip is enough.
            items = items.filter { unique.insert($0.style.rawValue + "|" + $0.text).inserted }
            if !voice.missingClips(items, voiceID: voiceID).isEmpty {
                _ = await voice.prepare(items, voiceID: voiceID, parallel: 1) { _ in }
                generated = true
            }
        }
        if generated { voice.syncToWatch() }
    }
}
#endif
