#if os(iOS)
import SwiftData
import UIKit
import MariaCore

/// Use a practice once – on this iPhone, the watch, an iPad or the Mac – and its voice is here for offline use
/// (and goes on to the watch). Looks at the practices of recent journal entries and generates the ElevenLabs clips
/// this iPhone doesn't have yet, one at a time in the background. Clips are stored by their text, voice and style,
/// so nothing is generated twice – only sentences you edited.
///
/// Runs on launch, on every activation and after every iCloud import – so it is cheap when there is nothing to do:
/// within `quietPeriod` of the last run it only starts again when the journal, the routine or the voice changed,
/// and the per-sentence check (script parsing, file names) runs off the main thread.
@MainActor
enum VoicePrefetch {
    private static var running = false
    /// Practices used in this many days count as "used".
    static let days = 45
    static let maxPractices = 30
    /// A run within this time of the last one only happens when something changed.
    static let quietPeriod: TimeInterval = 600

    private static var lastRun: Date?
    private static var lastSignature: Int?

    /// One practice or the routine lines: what to speak and in which voice.
    private struct Job: Sendable {
        let items: [SpeechItem]
        let voiceID: String
        let isRoutine: Bool
    }

    static func run(app: AppModel, context: ModelContext) async {
        let voice = app.voice
        guard !running, voice.usesElevenLabs, UIDevice.current.userInterfaceIdiom == .phone, !MariaStore.isScreenshotRun else { return }

        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let window = #Predicate<SessionLog> { $0.startedAt >= cutoff }
        // New journal entries (here or from another device), an edited routine or another voice: worth a new look.
        let store = RoutineStore.shared
        var hasher = Hasher()
        hasher.combine((try? context.fetchCount(FetchDescriptor<SessionLog>(predicate: window))) ?? 0)
        hasher.combine(store.morning)
        hasher.combine(store.prayers)
        hasher.combine(store.incantations)
        hasher.combine(voice.primaryVoiceID)
        hasher.combine(voice.alternateVoiceID)
        hasher.combine(voice.modelID)
        let signature = hasher.finalize()
        if let lastRun, Date().timeIntervalSince(lastRun) < quietPeriod, signature == lastSignature { return }

        running = true
        defer { running = false }
        lastRun = Date()
        lastSignature = signature

        let descriptor = FetchDescriptor<SessionLog>(predicate: window, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        let logs = (try? context.fetch(descriptor)) ?? []
        // Everything used in the window (prayers and incantations too); the practices themselves, newest first, up
        // to `maxPractices`.
        var seen = Set<String>()
        var ids: [String] = []
        for log in logs where !log.practiceExternalID.isEmpty && seen.insert(log.practiceExternalID).inserted {
            if ids.count < maxPractices, !log.practiceExternalID.hasPrefix("routine.") { ids.append(log.practiceExternalID) }
        }

        // What each practice speaks (cheap: the practice's script, on the main thread where the store lives) …
        var jobs: [Job] = []
        for id in ids {
            guard let practice = LibraryService.practice(externalID: id, in: context) else { continue }
            let spec = BreathingStore.apply(to: practice.spec)
            let items = PlayerModel.speechItems(Timeline(spec: spec), style: spec.style)
            guard let voiceID = PlayerModel.startVoiceID(for: spec, voice: voice), !items.isEmpty else { continue }
            jobs.append(Job(items: items, voiceID: voiceID, isRoutine: false))
        }
        // The morning routine's lines (time, breathing cues, prayer, affirmations) and the prayers you used – here
        // and, sent on, on the watch. Only what is missing: an edited prayer or affirmation regenerates just that line.
        if let voiceID = voice.setup.voiceID(forPracticeVoice: "") {
            var items = RoutinePhrases.items(for: store.resolved(store.morning))
            for routine in store.prayers + store.incantations where seen.contains(routine.logID) {
                items += RoutinePhrases.items(for: routine)
            }
            var unique = Set<String>()
            // The same words come back in every cycle of a prayer – one clip is enough.
            items = items.filter { unique.insert($0.style.rawValue + "|" + $0.text).inserted }
            if !items.isEmpty { jobs.append(Job(items: items, voiceID: voiceID, isRoutine: true)) }
        }
        guard !jobs.isEmpty else { return }

        // … and which sentences are still missing: parsing every sentence and naming its clip runs off the main thread.
        let model = voice.modelID
        let planned = jobs
        let todo = await Task.detached(priority: .utility) { () -> [Job] in
            planned.filter { !VoiceService.missingClips($0.items, voiceID: $0.voiceID, modelID: model).isEmpty }
        }.value

        var generated = false
        for job in todo {
            // A session is starting or running: it gets ElevenLabs to itself – the rest follows on the next activation
            // (not only after the quiet period).
            guard !Task.isCancelled, app.player == nil, app.routine == nil else {
                lastSignature = nil
                break
            }
            let result = await voice.prepare(job.items, voiceID: job.voiceID, parallel: 1) { _ in }
            generated = true
            // Offline, quota used up or key rejected: try again next time (a changed journal, or after the quiet
            // period). A line ElevenLabs was too busy for doesn't stop the others.
            if result.stopped {
                lastSignature = nil
                break
            }
        }
        if generated { voice.syncToWatch() }
    }
}
#endif
