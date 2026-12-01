import AVFoundation
import Observation
import MariaCore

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

    var primaryVoiceID: String { didSet { UserDefaults.standard.set(primaryVoiceID, forKey: Prefs.primaryVoiceID) } }
    var primaryVoiceName: String { didSet { UserDefaults.standard.set(primaryVoiceName, forKey: Prefs.primaryVoiceName) } }
    var alternateVoiceID: String { didSet { UserDefaults.standard.set(alternateVoiceID, forKey: Prefs.alternateVoiceID) } }
    var alternateVoiceName: String { didSet { UserDefaults.standard.set(alternateVoiceName, forKey: Prefs.alternateVoiceName) } }
    var modelID: String { didSet { UserDefaults.standard.set(modelID, forKey: Prefs.voiceModel) } }
    var appleVoiceID: String { didSet { UserDefaults.standard.set(appleVoiceID, forKey: Prefs.appleVoiceID) } }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let speechDelegate = SpeechDelegate()
    @ObservationIgnored private let playerDelegate = PlayerDelegate()
    @ObservationIgnored private var finishHandler: (() -> Void)?
    @ObservationIgnored private var pendingApplePieces: [SpeechPiece] = []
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
            Task { @MainActor in self?.appleUtteranceFinished() }
        }
        playerDelegate.onFinish = { [weak self] in
            Task { @MainActor in self?.clipFinished() }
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
        case .primary: return primaryVoiceName.isEmpty ? "Main voice" : primaryVoiceName
        case .alternate: return alternateVoiceName.isEmpty ? "Second voice" : alternateVoiceName
        case .apple: return "Apple voice (offline)"
        }
    }

    /// A practice-level voice string ("male", "female", "apple" or an ElevenLabs id) → choice + optional explicit id.
    func resolve(_ practiceVoice: String) -> (choice: VoiceChoice, explicitID: String?) {
        let key = practiceVoice.trimmingCharacters(in: .whitespaces).lowercased()
        switch key {
        case "", "default", "male", "primary", "dallin": return (.primary, nil)
        case "female", "alternate", "second", "girl", "woman": return (.alternate, nil)
        case "apple", "system", "offline": return (.apple, nil)
        default: return (.primary, practiceVoice.trimmingCharacters(in: .whitespaces))
        }
    }

    // MARK: Cache

    nonisolated static var cacheDirectory: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("VoiceCache", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func clipURL(for item: SpeechItem, voiceID: String) -> URL {
        let key = Fingerprint.voiceClip(text: item.text, voiceID: voiceID, modelID: modelID, style: item.style)
        return Self.cacheDirectory.appendingPathComponent("\(key).mp3")
    }

    func cachedClip(for item: SpeechItem, voiceID: String?) -> URL? {
        guard let voiceID else { return nil }
        let url = clipURL(for: item, voiceID: voiceID)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func missingClips(_ items: [SpeechItem], voiceID: String?) -> [SpeechItem] {
        guard let voiceID else { return [] }
        return items.filter { cachedClip(for: $0, voiceID: voiceID) == nil }
    }

    var cacheSizeText: String {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: Self.cacheDirectory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) + " · \(files.count) clips"
    }

    func clearCache() {
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: Self.cacheDirectory, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: url)
        }
    }

    /// Generates every missing clip. Returns the number of failures.
    func prepare(_ items: [SpeechItem], voiceID: String?, progress: @escaping (Double) -> Void) async -> (failed: Int, error: String?) {
        guard let voiceID, let key = apiKey else { return (0, nil) }
        let missing = missingClips(items, voiceID: voiceID)
        guard !missing.isEmpty else {
            progress(1)
            return (0, nil)
        }
        let client = ElevenLabsClient(apiKey: key)
        let model = modelID
        var failed = 0
        var lastError: String?
        for (index, item) in missing.enumerated() {
            if Task.isCancelled { break }
            let url = clipURL(for: item, voiceID: voiceID)
            do {
                let data = try await client.speech(text: item.text, voiceID: voiceID, modelID: model, style: item.style)
                try data.write(to: url, options: .atomic)
            } catch {
                failed += 1
                lastError = error.localizedDescription
                if case ElevenLabsError.http(let code, _)? = error as? ElevenLabsError, code == 401 || code == 402 || code == 429 {
                    failed += missing.count - index - 1
                    break
                }
            }
            progress(Double(index + 1) / Double(missing.count))
        }
        self.lastError = lastError
        return (failed, lastError)
    }

    // MARK: Playback

    var isSpeaking: Bool { (player?.isPlaying ?? false) || synthesizer.isSpeaking }

    /// Speaks an item with the given ElevenLabs voice if a clip exists, otherwise with the Apple voice.
    func speak(_ item: SpeechItem, voiceID: String?, volume: Float, onFinish: @escaping () -> Void) {
        stop()
        finishHandler = onFinish
        AudioSessionManager.activate()
        if let url = cachedClip(for: item, voiceID: voiceID) {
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
        speakWithApple(item, volume: volume)
    }

    func pause() {
        player?.pause()
        if synthesizer.isSpeaking { synthesizer.pauseSpeaking(at: .word) }
    }

    func resume() {
        player?.play()
        if synthesizer.isPaused { synthesizer.continueSpeaking() }
    }

    func stop() {
        finishHandler = nil
        player?.stop()
        player = nil
        pendingApplePieces = []
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func clipFinished() {
        let handler = finishHandler
        finishHandler = nil
        player = nil
        handler?()
    }

    private func speakWithApple(_ item: SpeechItem, volume: Float) {
        let pieces = SpeechScript.pieces(item.text)
        var utterances: [AVSpeechUtterance] = []
        for piece in pieces {
            switch piece {
            case .text(let text):
                let u = AVSpeechUtterance(string: text)
                u.rate = AVSpeechUtteranceDefaultSpeechRate * (item.style.appleSpeechRate / 0.5)
                u.pitchMultiplier = item.style.applePitch
                u.volume = volume
                u.voice = appleVoice
                u.postUtteranceDelay = 0.25
                utterances.append(u)
            case .pause(let seconds):
                if let last = utterances.last {
                    last.postUtteranceDelay += seconds
                } else {
                    let u = AVSpeechUtterance(string: " ")
                    u.postUtteranceDelay = seconds
                    u.volume = 0
                    utterances.append(u)
                }
            }
        }
        guard !utterances.isEmpty else {
            clipFinished()
            return
        }
        speechDelegate.remaining = utterances.count
        for u in utterances { synthesizer.speak(u) }
    }

    private func appleUtteranceFinished() {
        speechDelegate.remaining -= 1
        if speechDelegate.remaining <= 0 { clipFinished() }
    }

    var appleVoice: AVSpeechSynthesisVoice? {
        if !appleVoiceID.isEmpty, let voice = AVSpeechSynthesisVoice(identifier: appleVoiceID) { return voice }
        return Self.bestAppleVoices.first
    }

    /// English voices, best quality first.
    static var bestAppleVoices: [AVSpeechSynthesisVoice] {
        let preferred = Locale.preferredLanguages.first?.prefix(2).lowercased() ?? "en"
        let all = AVSpeechSynthesisVoice.speechVoices()
        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            switch v.quality {
            case .premium: return 0
            case .enhanced: return 1
            default: return 2
            }
        }
        let english = all.filter { $0.language.hasPrefix("en") }
        let local = all.filter { $0.language.lowercased().hasPrefix(preferred) }
        let pool = english.isEmpty ? local : english
        return pool.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
    }
}

private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onFinish: (() -> Void)?
    var remaining = 0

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
