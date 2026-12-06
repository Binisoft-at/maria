import AVFoundation
import MariaCore

/// Device-local sound settings on the watch.
enum WatchSound {
    static let enabledKey = "watch.sound"
    static let voiceKey = "watch.voice"
    static let chimesKey = "watch.chimes"
    static let headphonesKey = "watch.headphones"
    static let volumeKey = "watch.volume"

    static func bool(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil ? value : UserDefaults.standard.bool(forKey: key)
    }

    static var enabled: Bool { bool(enabledKey, default: true) }
    static var voice: Bool { bool(voiceKey, default: true) }
    static var chimes: Bool { bool(chimesKey, default: false) }
    static var headphones: Bool { bool(headphonesKey, default: false) }
    static var volume: Float {
        let v = UserDefaults.standard.object(forKey: volumeKey) == nil ? 1.0 : UserDefaults.standard.double(forKey: volumeKey)
        return Float(min(1, max(0.1, v)))
    }
}

/// Voice guidance, bowls and breathing chimes on Apple Watch.
/// Uses Apple speech (ElevenLabs clips live on the phone) and the same synthesized bowls as the phone,
/// pitched up an octave so the small watch speaker can carry them.
@MainActor
final class WatchAudio: NSObject {
    enum Chime: String { case inhale, exhale, hold }

    private let synthesizer = AVSpeechSynthesizer()
    private var players: [AVAudioPlayer] = []
    private var active = false
    private var stopped = false
    /// Sessions can overlap for a few seconds (closing bowl still ringing while the next one starts).
    private static var activeCount = 0
    private(set) var isEnabled = WatchSound.enabled
    private let volume = WatchSound.volume
    private lazy var voice: AVSpeechSynthesisVoice? = WatchAudio.bestVoice()

    var isSpeaking: Bool { synthesizer.isSpeaking }

    /// Activates the audio session. With headphones on, watchOS shows its route picker first.
    func start() {
        isEnabled = WatchSound.enabled
        guard isEnabled, !active else { return }
        let session = AVAudioSession.sharedInstance()
        if WatchSound.headphones {
            do {
                try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio, options: [])
            } catch {
                print("[Maria] Watch audio category failed: \(error)")
            }
            session.activate(options: []) { [weak self] success, error in
                if let error { print("[Maria] Watch audio route failed: \(error)") }
                Task { @MainActor in
                    guard let self, success, !self.active, !self.stopped else { return }
                    self.active = true
                    WatchAudio.activeCount += 1
                }
            }
        } else {
            do {
                try session.setCategory(.playback, mode: .spokenAudio, options: [])
                try session.setActive(true)
                active = true
                WatchAudio.activeCount += 1
            } catch {
                print("[Maria] Watch audio session failed: \(error)")
            }
        }
        WatchAudio.warmUp()
    }

    func stop() {
        stopped = true
        synthesizer.stopSpeaking(at: .immediate)
        players.forEach { $0.stop() }
        players.removeAll()
        guard active else { return }
        active = false
        WatchAudio.activeCount -= 1
        guard WatchAudio.activeCount <= 0 else { return }
        WatchAudio.activeCount = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func pause() {
        if synthesizer.isSpeaking { synthesizer.pauseSpeaking(at: .word) }
        players.removeAll { !$0.isPlaying }
        players.forEach { $0.pause() }
    }

    func resume() {
        if synthesizer.isPaused { synthesizer.continueSpeaking() }
        players.forEach { $0.play() }
    }

    // MARK: Voice

    func speak(_ item: SpeechItem, gain: Float = 1) {
        guard isEnabled, WatchSound.voice else { return }
        var utterances: [AVSpeechUtterance] = []
        for piece in SpeechScript.pieces(item.text) {
            switch piece {
            case .text(let text):
                let u = AVSpeechUtterance(string: text)
                u.rate = AVSpeechUtteranceDefaultSpeechRate * (item.style.appleSpeechRate / 0.5)
                u.pitchMultiplier = item.style.applePitch
                u.volume = volume * gain
                u.voice = voice
                u.postUtteranceDelay = 0.25
                utterances.append(u)
            case .pause(let seconds):
                if let last = utterances.last {
                    last.postUtteranceDelay += seconds
                }
            }
        }
        utterances.forEach { synthesizer.speak($0) }
    }

    /// Stops a line that is still being spoken, e.g. when the next segment starts early.
    func interruptSpeech() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .word) }
    }

    // MARK: Bowls and chimes

    func ring(_ bell: BellSound) {
        guard isEnabled else { return }
        play(WatchAudio.file(named: "watch-bell-\(bell.rawValue)") { WatchAudio.render(bell) }, gain: 1)
    }

    func chime(_ chime: Chime) {
        guard isEnabled, WatchSound.chimes else { return }
        play(WatchAudio.file(named: "watch-chime-\(chime.rawValue)") { WatchAudio.renderChime(chime) }, gain: 0.6)
    }

    private func play(_ url: URL?, gain: Float) {
        guard let url else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = volume * gain
            player.prepareToPlay()
            player.play()
            players.removeAll { !$0.isPlaying }
            players.append(player)
        } catch {
            print("[Maria] Watch sound failed: \(error)")
        }
    }

    // MARK: Rendering (cached as WAV)

    private nonisolated static let sampleRate = 22_050.0

    nonisolated static func render(_ bell: BellSound) -> [Float] {
        switch bell {
        case .strike: return BellSynth.render(fundamental: 440, duration: 5, sampleRate: sampleRate, brightness: 1)
        case .soft: return BellSynth.render(fundamental: 660, duration: 3.5, sampleRate: sampleRate, brightness: 0.6)
        case .closing:
            let one = BellSynth.render(fundamental: 392, duration: 5.5, sampleRate: sampleRate)
            let gap = Int(2.2 * sampleRate)
            var out = [Float](repeating: 0, count: one.count + gap * 2)
            for (k, gain) in [(0, Float(1)), (1, Float(0.8)), (2, Float(0.65))] {
                let offset = k * gap
                for i in 0..<one.count where offset + i < out.count {
                    out[offset + i] += one[i] * gain
                }
            }
            let peak = out.reduce(Float(0)) { max($0, abs($1)) }
            if peak > 0 { for i in out.indices { out[i] *= 0.85 / peak } }
            return out
        }
    }

    nonisolated static func renderChime(_ chime: Chime) -> [Float] {
        let frequency: Double
        switch chime {
        case .inhale: frequency = 1046.5
        case .exhale: frequency = 784.0
        case .hold: frequency = 880.0
        }
        return BellSynth.chime(frequency: frequency, duration: 0.9, sampleRate: sampleRate)
    }

    /// Pre-renders the sounds in the background so the first strike has no delay.
    nonisolated static func warmUp() {
        Task.detached(priority: .utility) {
            for bell in BellSound.allCases {
                _ = file(named: "watch-bell-\(bell.rawValue)") { render(bell) }
            }
            for chime in [Chime.inhale, .exhale, .hold] {
                _ = file(named: "watch-chime-\(chime.rawValue)") { renderChime(chime) }
            }
        }
    }

    nonisolated static func file(named name: String, render: () -> [Float]) -> URL? {
        let fm = FileManager.default
        guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("MariaSounds", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name)-v1.wav")
        if fm.fileExists(atPath: url.path) { return url }
        do {
            try WAV.encode(render(), sampleRate: Int(sampleRate)).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: Voice choice

    /// English voice, best quality first (the watch usually has the compact ones).
    static func bestVoice() -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices()
        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            switch v.quality {
            case .premium: return 0
            case .enhanced: return 1
            default: return 2
            }
        }
        let english = all.filter { $0.language.hasPrefix("en") }
        func us(_ v: AVSpeechSynthesisVoice) -> Int { v.language == "en-US" ? 0 : 1 }
        if let best = english.sorted(by: { (rank($0), us($0), $0.name) < (rank($1), us($1), $1.name) }).first {
            return best
        }
        return AVSpeechSynthesisVoice(language: "en-US")
    }
}
