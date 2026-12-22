#if os(iOS)
import Foundation
import WatchConnectivity
import MariaCore

/// Hands the voice setup and the generated ElevenLabs clips to Apple Watch,
/// so guidance on the wrist uses the same voice as the phone instead of an Apple voice.
/// Transfers run in the background; the watch stores the clips under the same file names.
final class WatchBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchBridge()

    /// Where the names of the files the watch already has used to be kept (moved into `sentFile`).
    private static let sentKey = "watch.sentClips"
    private static let sentAudioKey = "watch.sentRoutineAudio"
    private static let contextKey = "voiceSetup"
    private static let breathingKey = "breathing"
    private static let languageKey = "language"
    /// Enough for every practice in a normal library; newest clips go first.
    private static let maxQueued = 400

    private let queue = DispatchQueue(label: "at.binisoft.maria.watchbridge")
    private var setup: VoiceSetup?
    /// The morning routine as JSON and the audio files it uses.
    private var routine: Data?
    private var prayers: Data?
    private var incantations: Data?
    /// The recordings of the morning routine and of your incantations.
    private var routineFiles: [String] = []
    /// The application context last handed to the system (this launch). The phone calls `sync` on every
    /// activation and after each clip – an unchanged context isn't sent (and doesn't wake the watch) again.
    private var lastContext: NSDictionary?
    /// More clips than fit in one go (a long practice, a whole prayer list): the next ones follow as transfers finish.
    private var moreClipsWaiting = false
    /// The files the watch already has – in memory, saved (debounced) as one small JSON file. Only used on `queue`.
    private var sent: SentFiles?
    private var saveScheduled = false
    /// `ClipIndex.generation` at the last scan of the clip folder: no new clip since, nothing to look for.
    private var scannedGeneration = -1
    /// A transfer failed or the watch was reset: the next flush scans the folder even without new clips.
    private var needsScan = true

    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }

    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    /// Call on launch, when the app becomes active, after clips were generated and when voice settings change.
    /// Without a setup, the last one is sent again (e.g. after breathing choices changed).
    func sync(setup: VoiceSetup? = nil) {
        queue.async {
            if let setup { self.setup = setup }
            self.flush()
        }
    }

    /// Call on launch and whenever the routine changed: the watch gets the routine and its audio files.
    /// Only takes the routines (plain values) on the main thread – encoding and compressing them happens on `queue`,
    /// so the call at launch costs nothing before the first frame.
    @MainActor
    func syncRoutine() {
        let store = RoutineStore.shared
        let morning = store.morning
        let prayerList = store.prayers
        let incantationList = store.incantations
        queue.async {
            // The same data RoutineStore's `contextData`, `prayersContextData` and `incantationsContextData` give.
            self.routine = morning.encoded()
            self.prayers = Self.compressed(prayerList)
            self.incantations = Self.compressed(incantationList)
            var files = RoutineAudio.names(in: morning, includeMusic: false)
            for incantation in incantationList {
                files += RoutineAudio.names(in: incantation, includeMusic: false).filter { !files.contains($0) }
            }
            self.routineFiles = files
            self.flush()
        }
    }

    /// A list for the application context: JSON, compressed (the context is small); nil for an empty list.
    private static func compressed(_ list: [Routine]) -> Data? {
        guard !list.isEmpty, let data = RoutineStore.encodeList(list) else { return nil }
        return try? (data as NSData).compressed(using: .lzfse) as Data
    }

    /// The phone's cache was cleared – clips generated again will be sent again.
    func forgetSentClips() {
        queue.async {
            self.sentFiles.clips.removeAll()
            self.needsScan = true
            self.saveSentSoon()
        }
    }

    // MARK: What the watch has

    private struct SentFiles: Codable {
        var clips: Set<String> = []
        var audio: Set<String> = []
    }

    private static var sentFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("watch-sent.json")
    }

    /// Loaded on first use; the lists that used to live in UserDefaults move into the file once.
    private var sentFiles: SentFiles {
        get {
            if let sent { return sent }
            var loaded = SentFiles()
            if let data = try? Data(contentsOf: Self.sentFile), let decoded = try? JSONDecoder().decode(SentFiles.self, from: data) {
                loaded = decoded
            } else {
                let defaults = UserDefaults.standard
                loaded.clips = Set(defaults.stringArray(forKey: Self.sentKey) ?? [])
                loaded.audio = Set(defaults.stringArray(forKey: Self.sentAudioKey) ?? [])
                if !loaded.clips.isEmpty || !loaded.audio.isEmpty { saveSentSoon() }
            }
            sent = loaded
            return loaded
        }
        set { sent = newValue }
    }

    /// Hundreds of transfers finish in a row: written once, a moment after the last.
    private func saveSentSoon() {
        guard !saveScheduled else { return }
        saveScheduled = true
        queue.asyncAfter(deadline: .now() + 2) {
            self.saveScheduled = false
            guard let sent = self.sent, let data = try? JSONEncoder().encode(sent) else { return }
            do {
                try data.write(to: Self.sentFile, options: .atomic)
                UserDefaults.standard.removeObject(forKey: Self.sentKey)
                UserDefaults.standard.removeObject(forKey: Self.sentAudioKey)
            } catch {
                print("[Maria] Watch transfer list not saved: \(error)")
            }
        }
    }

    // MARK: Sending

    private func flush() {
        guard let session, session.activationState == .activated else { return }
        guard session.isPaired, session.isWatchAppInstalled else {
            // Reinstalling the watch app starts empty – send everything again then.
            if !sentFiles.clips.isEmpty || !sentFiles.audio.isEmpty {
                sentFiles = SentFiles()
                saveSentSoon()
            }
            needsScan = true
            lastContext = nil
            return
        }
        var context: [String: Any] = [Self.breathingKey: BreathingStore.all(), Self.languageKey: AppLanguage.current.rawValue]
        if let setup, let data = try? JSONEncoder().encode(setup) { context[Self.contextKey] = data }
        if let routine { context[RoutineStore.contextKey] = routine }
        if let prayers { context[RoutineStore.prayersContextKey] = prayers }
        if let incantations { context[RoutineStore.incantationsContextKey] = incantations }
        let snapshot = context as NSDictionary
        if lastContext?.isEqual(snapshot) != true {
            do {
                try session.updateApplicationContext(context)
                lastContext = snapshot
            } catch {
                print("[Maria] Watch context failed: \(error)")
            }
        }
        sendClips(session)
        sendRoutineAudio(session)
    }

    /// Incantations and music you added – sent once each; a file you replace gets a new name.
    private func sendRoutineAudio(_ session: WCSession) {
        let sent = sentFiles.audio
        let inFlight = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?["name"] as? String })
        for name in routineFiles where !sent.contains(name) && !inFlight.contains(name) && RoutineAudio.exists(name) {
            session.transferFile(RoutineAudio.url(name), metadata: ["name": name, "kind": "routineAudio"])
        }
    }

    private func sendClips(_ session: WCSession) {
        // Nothing generated since the last look and nothing left over: the folder (thousands of clips) isn't listed.
        let generation = ClipIndex.shared.generation
        guard needsScan || moreClipsWaiting || generation != scannedGeneration else { return }
        scannedGeneration = generation
        needsScan = false
        let sent = sentFiles.clips
        let inFlight = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?["name"] as? String })
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: VoiceService.cacheDirectory, includingPropertiesForKeys: Array(keys))) ?? []
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
        }
        // The date is read once per file (not twice per comparison while sorting).
        let fresh = files
            .filter { $0.pathExtension == "mp3" && !sent.contains($0.lastPathComponent) && !inFlight.contains($0.lastPathComponent) }
            .map { (url: $0, modified: modified($0)) }
            .sorted { $0.modified > $1.modified }
        let room = max(0, Self.maxQueued - inFlight.count)
        moreClipsWaiting = fresh.count > room
        for item in fresh.prefix(room) {
            session.transferFile(item.url, metadata: ["name": item.url.lastPathComponent])
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let error { print("[Maria] Watch session: \(error)") }
        // A (re)activated session – e.g. after switching watches – gets the full context once more.
        queue.async {
            self.lastContext = nil
            self.needsScan = true
            self.flush()
        }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard let name = fileTransfer.file.metadata?["name"] as? String else { return }
        if let error {
            print("[Maria] Clip transfer failed: \(error)")
            // Sent again with the next flush.
            queue.async { self.needsScan = true }
            return
        }
        let isAudio = fileTransfer.file.metadata?["kind"] as? String == "routineAudio"
        queue.async {
            if isAudio {
                if self.sentFiles.audio.insert(name).inserted { self.saveSentSoon() }
            } else {
                if self.sentFiles.clips.insert(name).inserted { self.saveSentSoon() }
            }
            if self.moreClipsWaiting, session.outstandingFileTransfers.count < Self.maxQueued / 2 {
                self.sendClips(session)
            }
        }
    }

    /// The watch asks again for recordings it is missing ("Request again" on an incantation that isn't ready there).
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard message["want"] as? String == "routineAudio", let names = message["names"] as? [String] else { return }
        queue.async {
            let inFlight = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?["name"] as? String })
            var forgot = false
            for name in names where RoutineAudio.isValidName(name) && RoutineAudio.exists(name) && !inFlight.contains(name) {
                if self.sentFiles.audio.remove(name) != nil { forgot = true }
                session.transferFile(RoutineAudio.url(name), metadata: ["name": name, "kind": "routineAudio"])
            }
            if forgot { self.saveSentSoon() }
        }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        queue.async { self.flush() }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // The user switched watches – reconnect to the new one.
        session.activate()
    }
}
#endif
