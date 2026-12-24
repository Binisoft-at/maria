import AVFoundation
#if os(iOS)
import UIKit
#endif
import Observation
import MariaCore

/// One clip = one sentence or one counted word of a speech item (see `SpeechScript.steps`).
struct ClipRequest: Hashable, Sendable {
    var text: String
    var style: VoiceStyle
    /// Neighbouring sentences – ElevenLabs keeps the intonation flowing across clips.
    var previous: String?
    var next: String?

    static func == (a: ClipRequest, b: ClipRequest) -> Bool { a.text == b.text && a.style == b.style }

    func hash(into hasher: inout Hasher) {
        hasher.combine(text)
        hasher.combine(style)
    }
}

private struct ClipOutcome: Sendable {
    var error: String?
    /// Key rejected, quota used up or rate limited – stop asking.
    var fatal = false
}

enum VoiceChoice: String, CaseIterable, Identifiable {
    case primary
    case alternate
    case apple

    var id: String { rawValue }
}

/// Everything about the speaking voice: ElevenLabs settings & cache, Apple fallback, playback.
@MainActor
@Observable
final class VoiceService {
    /// The ElevenLabs key – shared with the other Binisoft apps (`Keychain.sharedString`, service `at.binisoft.shared`).
    private static let keyAccount = "elevenlabs.apiKey"

    private(set) var hasAPIKey: Bool = false
    var voices: [ElevenLabsVoice] = []
    var subscription: ElevenLabsSubscription?
    var lastError: String?
    var isLoadingVoices = false

    var primaryVoiceID: String { didSet { UserDefaults.standard.set(primaryVoiceID, forKey: Prefs.primaryVoiceID); syncToWatch() } }
    var primaryVoiceName: String { didSet { UserDefaults.standard.set(primaryVoiceName, forKey: Prefs.primaryVoiceName) } }
    var alternateVoiceID: String { didSet { UserDefaults.standard.set(alternateVoiceID, forKey: Prefs.alternateVoiceID); syncToWatch() } }
    var alternateVoiceName: String { didSet { UserDefaults.standard.set(alternateVoiceName, forKey: Prefs.alternateVoiceName) } }
    var modelID: String { didSet { UserDefaults.standard.set(modelID, forKey: Prefs.voiceModel); syncToWatch() } }
    var appleVoiceID: String { didSet { UserDefaults.standard.set(appleVoiceID, forKey: Prefs.appleVoiceID); syncToWatch() } }

    @ObservationIgnored private var player: AVAudioPlayer?
    /// Made on the first Apple-voice line, not at launch (creating it talks to the speech service).
    @ObservationIgnored private var synthesizerStorage: AVSpeechSynthesizer?
    @ObservationIgnored private let speechDelegate = SpeechDelegate()
    @ObservationIgnored private let playerDelegate = PlayerDelegate()
    @ObservationIgnored private let sequencer = SpeechSequencer()
    @ObservationIgnored private var lineDone: (() -> Void)?
    /// The Apple-voice line being spoken – a finish callback for an earlier line is ignored.
    @ObservationIgnored private var currentUtterance: AVSpeechUtterance?
    @ObservationIgnored private var previewPlayer: AVPlayer?
    @ObservationIgnored private var appleVoiceCache: (key: String, at: Date, voice: AVSpeechSynthesisVoice?)?
    /// Clips being generated right now, shared by every `prepare` (session, background prefetch, download button).
    @ObservationIgnored private var inFlight: [URL: Task<ClipOutcome, Never>] = [:]
    @ObservationIgnored private var activeFetches = 0
    @ObservationIgnored private var fetchWaiters: [CheckedContinuation<Void, Never>] = []
    /// Another Binisoft app may add or remove the shared key while Maria is in the background.
    @ObservationIgnored private var activeObserver: NSObjectProtocol?

    init() {
        let d = UserDefaults.standard
        primaryVoiceID = d.string(forKey: Prefs.primaryVoiceID) ?? ""
        primaryVoiceName = d.string(forKey: Prefs.primaryVoiceName) ?? ""
        alternateVoiceID = d.string(forKey: Prefs.alternateVoiceID) ?? ""
        alternateVoiceName = d.string(forKey: Prefs.alternateVoiceName) ?? ""
        modelID = d.string(forKey: Prefs.voiceModel) ?? ElevenLabsModel.multilingualV2.rawValue
        appleVoiceID = d.string(forKey: Prefs.appleVoiceID) ?? ""
        hasAPIKey = !(Keychain.sharedString(for: Self.keyAccount) ?? "").isEmpty
        // The finished object travels along: a callback that arrives after the next line has started must not end it.
        speechDelegate.onFinish = { [weak self] utterance in
            Task { @MainActor in self?.utteranceFinished(utterance) }
        }
        playerDelegate.onFinish = { [weak self] finished in
            Task { @MainActor in self?.clipFinished(finished) }
        }
        #if os(iOS)
        let becameActive = UIApplication.didBecomeActiveNotification
        #else
        let becameActive = Notification.Name("NSApplicationDidBecomeActiveNotification")
        #endif
        activeObserver = NotificationCenter.default.addObserver(forName: becameActive, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reloadKey() }
        }
    }

    private var synthesizer: AVSpeechSynthesizer {
        if let synthesizerStorage { return synthesizerStorage }
        let made = AVSpeechSynthesizer()
        made.delegate = speechDelegate
        synthesizerStorage = made
        return made
    }

    // MARK: Key & account

    private var apiKey: String? {
        let key = Keychain.sharedString(for: Self.keyAccount)
        return (key?.isEmpty ?? true) ? nil : key
    }

    /// Reads the key again (the app came to the front – another Binisoft app may have added or removed it).
    func reloadKey() {
        let has = apiKey != nil
        guard has != hasAPIKey else { return }
        hasAPIKey = has
        voices = []
        subscription = nil
        syncToWatch()
    }

    /// Saves or (empty) removes the key – for the other Binisoft apps too, they share it.
    func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Keychain.deleteShared(Self.keyAccount)
        } else {
            Keychain.setShared(trimmed, for: Self.keyAccount)
        }
        hasAPIKey = !trimmed.isEmpty
        voices = []
        subscription = nil
        syncToWatch()
    }

    var maskedKey: String {
        guard let key = apiKey else { return "" }
        return "••••" + String(key.suffix(4))
    }

    func refreshAccount() async {
        guard let key = apiKey else { return }
        isLoadingVoices = true
        defer { isLoadingVoices = false }
        let client = ElevenLabsClient(apiKey: key)
        do {
            voices = try await client.voices()
            lastError = nil
            autoPickVoices()
        } catch {
            lastError = error.localizedDescription
        }
        subscription = try? await client.subscription()
    }

    /// Picks "Dallin" (or the first male voice) as primary and a female voice as alternate if nothing is set.
    private func autoPickVoices() {
        if primaryVoiceID.isEmpty {
            if let dallin = voices.first(where: { $0.name.localizedCaseInsensitiveContains("dallin") })
                ?? voices.first(where: { $0.gender.lowercased() == "male" }) ?? voices.first {
                primaryVoiceID = dallin.id
                primaryVoiceName = dallin.name
            }
        }
        if alternateVoiceID.isEmpty {
            if let female = voices.first(where: { $0.gender.lowercased() == "female" && $0.id != primaryVoiceID }) {
                alternateVoiceID = female.id
                alternateVoiceName = female.name
            }
        }
    }

    func playPreview(_ voice: ElevenLabsVoice) {
        guard let url = voice.previewURL else { return }
        AudioSessionManager.activate()
        previewPlayer = AVPlayer(url: url)
        previewPlayer?.play()
    }

    // MARK: Voice resolution

    var usesElevenLabs: Bool { hasAPIKey && UserDefaults.standard.string(forKey: Prefs.voiceProvider) != "apple" }

    func voiceID(for choice: VoiceChoice) -> String? {
        guard usesElevenLabs else { return nil }
        switch choice {
        case .primary: return primaryVoiceID.isEmpty ? nil : primaryVoiceID
        case .alternate: return alternateVoiceID.isEmpty ? (primaryVoiceID.isEmpty ? nil : primaryVoiceID) : alternateVoiceID
        case .apple: return nil
        }
    }

    func displayName(for choice: VoiceChoice) -> String {
        switch choice {
        case .primary: return primaryVoiceName.isEmpty ? String(localized: "Main voice") : primaryVoiceName
        case .alternate: return alternateVoiceName.isEmpty ? String(localized: "Second voice") : alternateVoiceName
        case .apple: return String(localized: "Apple voice (offline)")
        }
    }

    /// A practice-level voice string ("male", "female", "apple" or an ElevenLabs id) → choice + optional explicit id.
    func resolve(_ practiceVoice: String) -> (choice: VoiceChoice, explicitID: String?) {
        let resolved = VoiceSetup.resolve(practiceVoice)
        return (VoiceChoice(rawValue: resolved.choice.rawValue) ?? .primary, resolved.explicitID)
    }

    /// Everything the watch needs to find the same clips (sent with them over WatchConnectivity).
    var setup: VoiceSetup {
        VoiceSetup(
            primaryVoiceID: primaryVoiceID,
            alternateVoiceID: alternateVoiceID,
            modelID: modelID,
            usesElevenLabs: usesElevenLabs,
            defaultChoice: VoiceSetup.Choice(rawValue: UserDefaults.standard.string(forKey: Prefs.defaultVoiceChoice) ?? "") ?? .primary,
            appleVoiceID: appleVoiceID
        )
    }

    /// Hands the voice setup and any new clips to Apple Watch.
    func syncToWatch() {
        #if os(iOS)
        WatchBridge.shared.sync(setup: setup)
        #endif
    }

    // MARK: Cache

    /// Created once – it is looked up for every clip (cache checks, playback, watch transfers).
    nonisolated static let cacheDirectory: URL = {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("VoiceCache", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    nonisolated static func clipRequests(_ items: [SpeechItem]) -> [ClipRequest] {
        var seen = Set<ClipRequest>()
        var out: [ClipRequest] = []
        for item in items {
            let texts = SpeechScript.steps(item.text, style: item.style).compactMap(\.text)
            for (i, text) in texts.enumerated() {
                let request = ClipRequest(
                    text: text,
                    style: item.style,
                    previous: i > 0 ? texts[i - 1] : nil,
                    next: i + 1 < texts.count ? texts[i + 1] : nil
                )
                if seen.insert(request).inserted { out.append(request) }
            }
        }
        return out
    }

    func clipURL(text: String, style: VoiceStyle, voiceID: String) -> URL {
        Self.clipURL(text: text, style: style, voiceID: voiceID, modelID: modelID)
    }

    nonisolated static func clipURL(text: String, style: VoiceStyle, voiceID: String, modelID: String) -> URL {
        let key = Fingerprint.voiceClip(text: text, voiceID: voiceID, modelID: modelID, style: style)
        return cacheDirectory.appendingPathComponent("\(key).mp3")
    }

    /// The clip of a line if it is in the cache – a look-up in `ClipIndex`, no file system access.
    func cachedClip(text: String, style: VoiceStyle, voiceID: String?) -> URL? {
        guard let voiceID else { return nil }
        let url = clipURL(text: text, style: style, voiceID: voiceID)
        return ClipIndex.shared.contains(url.lastPathComponent) ? url : nil
    }

    func missingClips(_ items: [SpeechItem], voiceID: String?) -> [ClipRequest] {
        guard let voiceID else { return [] }
        return Self.missingClips(items, voiceID: voiceID, modelID: modelID)
    }

    /// The planning part on its own (pure, any thread): splits the items into clips and keeps those not cached yet.
    nonisolated static func missingClips(_ items: [SpeechItem], voiceID: String, modelID: String) -> [ClipRequest] {
        clipRequests(items).filter {
            !ClipIndex.shared.contains(clipURL(text: $0.text, style: $0.style, voiceID: voiceID, modelID: modelID).lastPathComponent)
        }
    }

    /// `missingClips` off the main thread – for long scripts (a whole practice, a prayer list) that a screen asks about.
    func missingClipsInBackground(_ items: [SpeechItem], voiceID: String?) async -> [ClipRequest] {
        guard let voiceID else { return [] }
        let model = modelID
        return await Task.detached(priority: .userInitiated) {
            VoiceService.missingClips(items, voiceID: voiceID, modelID: model)
        }.value
    }

    var cacheSizeText: String {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: Self.cacheDirectory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) + " · " + String(localized: "\(files.count) clips")
    }

    func clearCache() {
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: Self.cacheDirectory, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: url)
        }
        ClipIndex.shared.reset()
        #if os(iOS)
        WatchBridge.shared.forgetSentClips()
        #endif
    }

    /// Generates every missing clip, `parallel` at a time (two while you wait, one in the background), and keeps it
    /// for good: clips are stored by their text, voice and style, so a sentence is only generated again after an edit.
    /// Returns the number of failures; offline, a rejected key or a used-up quota stop at once (`stopped`). A busy
    /// ElevenLabs is asked again a few times first.
    func prepare(_ items: [SpeechItem], voiceID: String?, parallel: Int = 2, progress: @escaping (Double) -> Void) async -> (failed: Int, error: String?, stopped: Bool) {
        guard let voiceID, let key = apiKey else { return (0, nil, false) }
        let missing = missingClips(items, voiceID: voiceID)
        guard !missing.isEmpty else {
            progress(1)
            return (0, nil, false)
        }
        let client = ElevenLabsClient(apiKey: key)
        let model = modelID
        let urls = missing.map { clipURL(text: $0.text, style: $0.style, voiceID: voiceID) }
        // In case the folder was removed while the app ran (it is created once at launch).
        try? FileManager.default.createDirectory(at: Self.cacheDirectory, withIntermediateDirectories: true)
        var finished = 0
        var failed = 0
        var lastError: String?
        var stopped = false
        await withTaskGroup(of: ClipOutcome.self) { group in
            var nextIndex = 0
            while nextIndex < min(max(1, parallel), missing.count) {
                let request = missing[nextIndex]
                let url = urls[nextIndex]
                nextIndex += 1
                group.addTask {
                    await self.fetchClip(request, url: url, client: client, voiceID: voiceID, model: model)
                }
            }
            while let outcome = await group.next() {
                finished += 1
                if let error = outcome.error {
                    failed += 1
                    lastError = error
                    if outcome.fatal { stopped = true }
                }
                progress(Double(finished) / Double(missing.count))
                if !stopped, !Task.isCancelled, nextIndex < missing.count {
                    let request = missing[nextIndex]
                    let url = urls[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await self.fetchClip(request, url: url, client: client, voiceID: voiceID, model: model)
                    }
                }
            }
        }
        if stopped { failed += missing.count - finished }
        self.lastError = lastError
        syncToWatch()
        return (failed, lastError, stopped)
    }

    // MARK: Background generation

    /// Voices still to make for things you used, one job after another. Unlike a session's own preparation this
    /// isn't cancelled when the session closes: what you ran once on the iPhone speaks in your voice from then on –
    /// here and, sent on, on the watch.
    @ObservationIgnored private var backgroundJobs: [(items: [SpeechItem], voiceID: String)] = []
    @ObservationIgnored private var backgroundRunner: Task<Void, Never>?

    func ensureInBackground(_ items: [SpeechItem], voiceID: String?) {
        guard let voiceID, usesElevenLabs, !items.isEmpty, !missingClips(items, voiceID: voiceID).isEmpty else { return }
        backgroundJobs.append((items, voiceID))
        guard backgroundRunner == nil else { return }
        backgroundRunner = Task { @MainActor [weak self] in
            #if os(iOS)
            // Closing the app right after a session: a little time to finish the clip in flight.
            let assertion = BackgroundAssertion(name: "Maria voice")
            defer { assertion.end() }
            #endif
            while let self, !self.backgroundJobs.isEmpty {
                let job = self.backgroundJobs.removeFirst()
                let result = await self.prepare(job.items, voiceID: job.voiceID) { _ in }
                // Offline, quota or key: the next start of the app tries again (VoicePrefetch).
                if result.stopped { self.backgroundJobs.removeAll() }
            }
            self?.backgroundRunner = nil
        }
    }

    /// ElevenLabs allows only a few requests at a time (two on the free plan) – more are answered with 429,
    /// which stops every download.
    private static let maxConcurrentFetches = 2

    /// One clip: waits for a free request slot, and awaits a clip that is already on its way instead of generating
    /// (and paying for) it twice. A request that has started is finished even if the caller is cancelled – the clip
    /// is kept for next time.
    private func fetchClip(_ request: ClipRequest, url: URL, client: ElevenLabsClient, voiceID: String, model: String) async -> ClipOutcome {
        if let running = inFlight[url] { return await running.value }
        if ClipIndex.shared.contains(url.lastPathComponent) { return ClipOutcome() }
        await acquireFetchSlot()
        if let running = inFlight[url] {
            releaseFetchSlot()
            return await running.value
        }
        if Task.isCancelled {
            releaseFetchSlot()
            return ClipOutcome(error: CancellationError().localizedDescription)
        }
        if ClipIndex.shared.contains(url.lastPathComponent) {
            releaseFetchSlot()
            return ClipOutcome()
        }
        let task = Task.detached(priority: .utility) {
            await VoiceService.generate(request, url: url, client: client, voiceID: voiceID, model: model)
        }
        inFlight[url] = task
        let outcome = await task.value
        inFlight[url] = nil
        releaseFetchSlot()
        return outcome
    }

    private func acquireFetchSlot() async {
        if activeFetches < Self.maxConcurrentFetches {
            activeFetches += 1
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            fetchWaiters.append(continuation)
        }
    }

    private func releaseFetchSlot() {
        if fetchWaiters.isEmpty {
            activeFetches = max(0, activeFetches - 1)
        } else {
            // The slot passes straight on to the next waiting clip.
            fetchWaiters.removeFirst().resume()
        }
    }

    private nonisolated static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .timedOut,
        .dataNotAllowed, .internationalRoamingOff, .dnsLookupFailed,
    ]

    /// One clip. A busy ElevenLabs (429, 5xx) or a dropped connection gets three more tries a few seconds apart; a
    /// rejected key, a used-up quota or no network stop the whole batch (`fatal`).
    private nonisolated static func generate(_ request: ClipRequest, url: URL, client: ElevenLabsClient, voiceID: String, model: String) async -> ClipOutcome {
        let delays: [UInt64] = [2, 6, 15]
        var attempt = 0
        while true {
            do {
                let data = try await client.speech(
                    text: request.text, voiceID: voiceID, modelID: model, style: request.style,
                    previousText: request.previous, nextText: request.next
                )
                try data.write(to: url, options: .atomic)
                ClipIndex.shared.add(url.lastPathComponent)
                return ClipOutcome()
            } catch {
                let api = error as? ElevenLabsError
                let urlError = error as? URLError
                let retryable = (api?.isTransient ?? false)
                    || urlError?.code == .networkConnectionLost || urlError?.code == .timedOut
                if retryable, attempt < delays.count, !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: delays[attempt] * 1_000_000_000)
                    attempt += 1
                    continue
                }
                var fatal = false
                // Still busy after three tries: this line waits for next time, the others go on.
                if let api, case .http(let code, _, _) = api, code == 401 || code == 402 || api.isQuotaExceeded {
                    fatal = true
                }
                // Offline (or no way through): don't make the session wait for every line – the Apple voice speaks
                // what's missing, and the clips are fetched the next time you're online.
                if let urlError, VoiceService.offlineCodes.contains(urlError.code) {
                    fatal = true
                }
                return ClipOutcome(error: error.localizedDescription, fatal: fatal)
            }
        }
    }

    /// The short lines Apple Watch speaks on its own (breathing cues) – generated here in the phone's
    /// ElevenLabs voices so the watch speaks them with the same voice (e.g. Dallin) instead of an Apple voice.
    func prepareWatchPhrases() async {
        guard usesElevenLabs else { return }
        var voiceIDs: [String] = []
        for id in [primaryVoiceID, alternateVoiceID] where !id.isEmpty && !voiceIDs.contains(id) {
            voiceIDs.append(id)
        }
        let items = WatchPhrases.items
        for id in voiceIDs where !missingClips(items, voiceID: id).isEmpty {
            _ = await prepare(items, voiceID: id) { _ in }
        }
    }

    // MARK: Playback

    /// The voice is busy with a line, including its pauses and counted beats.
    var isSpeaking: Bool { sequencer.isActive }

    /// Speaks an item sentence by sentence – ElevenLabs clips where they exist, otherwise the Apple voice –
    /// with the style's pauses between sentences and counts on their beat.
    func speak(_ item: SpeechItem, voiceID: String?, volume: Float, onFinish: @escaping () -> Void) {
        stop()
        AudioSessionManager.activate()
        let steps = SpeechScript.steps(item.text, style: item.style)
        sequencer.run(steps, speak: { [weak self] text, done in
            self?.speakLine(text, style: item.style, voiceID: voiceID, volume: volume, done: done)
        }, onFinish: onFinish)
    }

    func pause() {
        sequencer.pause()
        player?.pause()
        if let synthesizer = synthesizerStorage, synthesizer.isSpeaking { synthesizer.pauseSpeaking(at: .word) }
    }

    func resume() {
        player?.play()
        if let synthesizer = synthesizerStorage, synthesizer.isPaused { synthesizer.continueSpeaking() }
        sequencer.resume()
    }

    func stop() {
        sequencer.cancel()
        lineDone = nil
        player?.stop()
        player = nil
        currentUtterance = nil
        if let synthesizer = synthesizerStorage, synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func speakLine(_ text: String, style: VoiceStyle, voiceID: String?, volume: Float, done: @escaping () -> Void) {
        lineDone = done
        if let url = cachedClip(text: text, style: style, voiceID: voiceID) {
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.delegate = playerDelegate
                player.volume = volume
                player.prepareToPlay()
                self.player = player
                if player.play() { return }
                // Without a finish callback the guidance would hang here – the Apple voice speaks the line instead.
                self.player = nil
                print("[Maria] Could not start clip playback")
            } catch {
                print("[Maria] Could not play clip: \(error)")
            }
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (style.appleSpeechRate / 0.5)
        utterance.pitchMultiplier = style.applePitch
        utterance.volume = volume
        utterance.voice = appleVoice
        currentUtterance = utterance
        synthesizer.speak(utterance)
    }

    private func clipFinished(_ finished: AVAudioPlayer) {
        guard let player, player === finished else { return }
        lineFinished()
    }

    private func utteranceFinished(_ finished: AVSpeechUtterance) {
        guard let currentUtterance, currentUtterance === finished else { return }
        self.currentUtterance = nil
        lineFinished()
    }

    private func lineFinished() {
        player = nil
        let done = lineDone
        lineDone = nil
        done?()
    }

    /// Looked up for every spoken line – reading the system's voice list is slow, so the pick is kept for a minute.
    var appleVoice: AVSpeechSynthesisVoice? {
        let key = appleVoiceID + "|" + AppLanguage.current.rawValue
        if let cache = appleVoiceCache, cache.key == key, Date().timeIntervalSince(cache.at) < 60 {
            return cache.voice
        }
        let voice = SpeechVoices.best(preferring: appleVoiceID)
        appleVoiceCache = (key: key, at: Date(), voice: voice)
        return voice
    }

    /// Natural voices in the app's language, best quality first (no novelty or robotic voices).
    static var bestAppleVoices: [AVSpeechSynthesisVoice] { SpeechVoices.ranked }
}

/// The file names in the voice cache, read with one directory listing and kept in step when a clip is written or the
/// cache is cleared – so "is this line cached?" (asked for every sentence of a practice, on launch, by the ready
/// screen and the watch transfer) is a set look-up instead of a file system call. Thread-safe.
final class ClipIndex: @unchecked Sendable {
    static let shared = ClipIndex()

    private let lock = NSLock()
    private var names: Set<String>?
    private var changes = 0

    func contains(_ name: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if names == nil { names = Self.scan() }
        return names?.contains(name) ?? false
    }

    /// A clip was written.
    func add(_ name: String) {
        lock.lock()
        names?.insert(name)
        changes += 1
        lock.unlock()
    }

    /// The cache was cleared (or changed behind the index's back): the next look-up lists the folder again.
    func reset() {
        lock.lock()
        names = nil
        changes += 1
        lock.unlock()
    }

    /// Goes up with every new clip and every reset – lets the watch transfer skip its folder scan when nothing changed.
    var generation: Int {
        lock.lock()
        defer { lock.unlock() }
        return changes
    }

    private static func scan() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: VoiceService.cacheDirectory.path)) ?? [])
    }
}

#if os(iOS)
/// A little background time from iOS – given back when the work is done or when the time is up.
@MainActor
private final class BackgroundAssertion {
    private var id: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif

private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onFinish: ((AVSpeechUtterance) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinish?(utterance)
    }

    /// Cancelled by the system: the guidance goes on instead of waiting forever.
    /// (`VoiceService.stop` forgets the line first, so its own cancels are ignored.)
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onFinish?(utterance)
    }
}

private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate {
    var onFinish: ((AVAudioPlayer) -> Void)?

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish?(player)
    }

    /// A damaged clip ends its line instead of leaving the guidance waiting.
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        onFinish?(player)
    }
}
