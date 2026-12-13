import AVFoundation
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
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let speechDelegate = SpeechDelegate()
    @ObservationIgnored private let playerDelegate = PlayerDelegate()
    @ObservationIgnored private let sequencer = SpeechSequencer()
    @ObservationIgnored private var lineDone: (() -> Void)?
    @ObservationIgnored private var previewPlayer: AVPlayer?

    init() {
        let d = UserDefaults.standard
        primaryVoiceID = d.string(forKey: Prefs.primaryVoiceID) ?? ""
        primaryVoiceName = d.string(forKey: Prefs.primaryVoiceName) ?? ""
        alternateVoiceID = d.string(forKey: Prefs.alternateVoiceID) ?? ""
        alternateVoiceName = d.string(forKey: Prefs.alternateVoiceName) ?? ""
        modelID = d.string(forKey: Prefs.voiceModel) ?? ElevenLabsModel.multilingualV2.rawValue
        appleVoiceID = d.string(forKey: Prefs.appleVoiceID) ?? ""
        hasAPIKey = !(Keychain.string(for: Self.keyAccount) ?? "").isEmpty
        synthesizer.delegate = speechDelegate
        speechDelegate.onFinish = { [weak self] in
            Task { @MainActor in self?.lineFinished() }
        }
        playerDelegate.onFinish = { [weak self] in
            Task { @MainActor in self?.lineFinished() }
        }
    }

    // MARK: Key & account

    private var apiKey: String? {
        let key = Keychain.string(for: Self.keyAccount)
        return (key?.isEmpty ?? true) ? nil : key
    }

    func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Keychain.delete(Self.keyAccount)
        } else {
            Keychain.set(trimmed, for: Self.keyAccount)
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

    nonisolated static var cacheDirectory: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("VoiceCache", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func clipRequests(_ items: [SpeechItem]) -> [ClipRequest] {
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
        let key = Fingerprint.voiceClip(text: text, voiceID: voiceID, modelID: modelID, style: style)
        return Self.cacheDirectory.appendingPathComponent("\(key).mp3")
    }

    func cachedClip(text: String, style: VoiceStyle, voiceID: String?) -> URL? {
        guard let voiceID else { return nil }
        let url = clipURL(text: text, style: style, voiceID: voiceID)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func missingClips(_ items: [SpeechItem], voiceID: String?) -> [ClipRequest] {
        guard let voiceID else { return [] }
        return Self.clipRequests(items).filter { cachedClip(text: $0.text, style: $0.style, voiceID: voiceID) == nil }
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
        #if os(iOS)
        WatchBridge.shared.forgetSentClips()
        #endif
    }

    /// Generates every missing clip, `parallel` at a time (two while you wait, one in the background), and keeps it
    /// for good: clips are stored by their text, voice and style, so a sentence is only generated again after an edit.
    /// Returns the number of failures; offline, a rejected key or a used-up quota stop at once.
    func prepare(_ items: [SpeechItem], voiceID: String?, parallel: Int = 2, progress: @escaping (Double) -> Void) async -> (failed: Int, error: String?) {
        guard let voiceID, let key = apiKey else { return (0, nil) }
        let missing = missingClips(items, voiceID: voiceID)
        guard !missing.isEmpty else {
            progress(1)
            return (0, nil)
        }
        let client = ElevenLabsClient(apiKey: key)
        let model = modelID
        let urls = missing.map { clipURL(text: $0.text, style: $0.style, voiceID: voiceID) }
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
                    await VoiceService.generate(request, url: url, client: client, voiceID: voiceID, model: model)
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
                        await VoiceService.generate(request, url: url, client: client, voiceID: voiceID, model: model)
                    }
                }
            }
        }
        if stopped { failed += missing.count - finished }
        self.lastError = lastError
        syncToWatch()
        return (failed, lastError)
    }

    private nonisolated static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .timedOut,
        .dataNotAllowed, .internationalRoamingOff, .dnsLookupFailed,
    ]

    private nonisolated static func generate(_ request: ClipRequest, url: URL, client: ElevenLabsClient, voiceID: String, model: String) async -> ClipOutcome {
        do {
            let data = try await client.speech(
                text: request.text, voiceID: voiceID, modelID: model, style: request.style,
                previousText: request.previous, nextText: request.next
            )
            try data.write(to: url, options: .atomic)
            return ClipOutcome()
        } catch {
            var fatal = false
            if case ElevenLabsError.http(let code, _)? = error as? ElevenLabsError, code == 401 || code == 402 || code == 429 {
                fatal = true
            }
            // Offline (or no way through): don't make the session wait for every line – the Apple voice speaks
            // what's missing, and the clips are fetched the next time you're online.
            if let urlError = error as? URLError, VoiceService.offlineCodes.contains(urlError.code) {
                fatal = true
            }
            return ClipOutcome(error: error.localizedDescription, fatal: fatal)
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
        if synthesizer.isSpeaking { synthesizer.pauseSpeaking(at: .word) }
    }

    func resume() {
        player?.play()
        if synthesizer.isPaused { synthesizer.continueSpeaking() }
        sequencer.resume()
    }

    func stop() {
        sequencer.cancel()
        lineDone = nil
        player?.stop()
        player = nil
        if synthesizer.isSpeaking || synthesizer.isPaused {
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
                player.play()
                self.player = player
                return
            } catch {
                print("[Maria] Could not play clip: \(error)")
            }
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (style.appleSpeechRate / 0.5)
        utterance.pitchMultiplier = style.applePitch
        utterance.volume = volume
        utterance.voice = appleVoice
        synthesizer.speak(utterance)
    }

    private func lineFinished() {
        player = nil
        let done = lineDone
        lineDone = nil
        done?()
    }

    var appleVoice: AVSpeechSynthesisVoice? {
        SpeechVoices.best(preferring: appleVoiceID)
    }

    /// Natural voices in the app's language, best quality first (no novelty or robotic voices).
    static var bestAppleVoices: [AVSpeechSynthesisVoice] { SpeechVoices.ranked }
}

private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onFinish: (() -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinish?()
    }
}

private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate {
    var onFinish: (() -> Void)?

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish?()
    }
}
