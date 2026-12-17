#if os(iOS)
import Foundation
import WatchConnectivity
import MariaCore

/// Hands the voice setup and the generated ElevenLabs clips to Apple Watch,
/// so guidance on the wrist uses the same voice as the phone instead of an Apple voice.
/// Transfers run in the background; the watch stores the clips under the same file names.
final class WatchBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchBridge()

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
    @MainActor
    func syncRoutine() {
        let data = RoutineStore.shared.contextData
        let store = RoutineStore.shared
        let prayers = store.prayersContextData
        let incantations = store.incantationsContextData
        var files = RoutineAudio.names(in: store.morning, includeMusic: false)
        for incantation in store.incantations {
            files += RoutineAudio.names(in: incantation, includeMusic: false).filter { !files.contains($0) }
        }
        queue.async {
            self.routine = data
            self.prayers = prayers
            self.incantations = incantations
            self.routineFiles = files
            self.flush()
        }
    }

    /// The phone's cache was cleared – clips generated again will be sent again.
    func forgetSentClips() {
        queue.async { UserDefaults.standard.removeObject(forKey: Self.sentKey) }
    }

    // MARK: Sending

    private func flush() {
        guard let session, session.activationState == .activated else { return }
        guard session.isPaired, session.isWatchAppInstalled else {
            // Reinstalling the watch app starts empty – send everything again then.
            UserDefaults.standard.removeObject(forKey: Self.sentKey)
            UserDefaults.standard.removeObject(forKey: Self.sentAudioKey)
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
        let sent = Set(UserDefaults.standard.stringArray(forKey: Self.sentAudioKey) ?? [])
        let inFlight = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?["name"] as? String })
        for name in routineFiles where !sent.contains(name) && !inFlight.contains(name) && RoutineAudio.exists(name) {
            session.transferFile(RoutineAudio.url(name), metadata: ["name": name, "kind": "routineAudio"])
        }
    }

    private func sendClips(_ session: WCSession) {
        let sent = Set(UserDefaults.standard.stringArray(forKey: Self.sentKey) ?? [])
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
            self.flush()
        }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard let name = fileTransfer.file.metadata?["name"] as? String else { return }
        if let error {
            print("[Maria] Clip transfer failed: \(error)")
            return
        }
        let key = fileTransfer.file.metadata?["kind"] as? String == "routineAudio" ? Self.sentAudioKey : Self.sentKey
        queue.async {
            var sent = UserDefaults.standard.stringArray(forKey: key) ?? []
            if !sent.contains(name) {
                sent.append(name)
                UserDefaults.standard.set(sent, forKey: key)
            }
            if self.moreClipsWaiting, session.outstandingFileTransfers.count < Self.maxQueued / 2 {
                self.sendClips(session)
            }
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
