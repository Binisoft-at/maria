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
/// Speaks with the phone's ElevenLabs clips when the phone has sent them (see WatchBridge),
/// otherwise with a natural Apple voice. Bowls are the phone's bowls, a fifth higher for the small speaker.
@MainActor
final class WatchAudio: NSObject {
    enum Chime: String { case inhale, exhale, hold }

    private let synthesizer = AVSpeechSynthesizer()
    private var players: [AVAudioPlayer] = []
    private var clipPlayer: AVAudioPlayer?
    private let sequencer = SpeechSequencer()
    private let lineDelegate = WatchLineDelegate()
    private var lineDone: (() -> Void)?
    /// The clip player or utterance speaking the current line – a finish report from an earlier one is ignored.
    /// Held strongly and compared by identity, so a new player can't be mistaken for an old one at the same address.
    private var currentLine: AnyObject?
    /// A recording of your own (routine incantations) and what happens when it has played.
    private var trackPlayer: AVAudioPlayer?
    private let trackDelegate = WatchLineDelegate()
    private var trackDone: (() -> Void)?
    private var active = false
    private var stopped = false
    /// Paused by the session (not by an interruption) – an ended interruption doesn't resume then.
    private var userPaused = false
    private var interruptionObserver: NSObjectProtocol?
    /// Sessions can overlap for a few seconds (closing bowl still ringing while the next one starts).
    private static var activeCount = 0
    private(set) var isEnabled = WatchSound.enabled
    /// Maria's own volume below the watch's (Settings, or the crown during a session).
    private(set) var volume = WatchSound.volume
    /// The voice is muted for this run (controls page) – bowls, chimes and recordings go on.
    var voiceMuted = false
    private let setup = WatchBridge.setup
    private var voiceID: String?
    private lazy var voice: AVSpeechSynthesisVoice? = SpeechVoices.best(preferring: setup?.appleVoiceID)

    /// A line is playing, including its pauses and counted beats.
    var isSpeaking: Bool { sequencer.isActive }

    override init() {
        super.init()
        synthesizer.delegate = lineDelegate
        lineDelegate.onFinish = { [weak self] finished in
            Task { @MainActor in self?.lineFinished(finished) }
        }
        trackDelegate.onFinish = { [weak self] finished in
            Task { @MainActor in self?.trackFinished(finished) }
        }
    }

    /// Picks the phone's ElevenLabs voice for this practice (same rules as the phone).
    func prepare(for spec: PracticeSpec) {
        voiceID = setup?.voiceID(forPracticeVoice: spec.voice)
    }

    /// Routines speak in the phone's default voice – the iPhone generates the routine's lines (`RoutinePhrases`)
    /// in that voice and sends them over.
    func prepareRoutine() {
        voiceID = setup?.voiceID(forPracticeVoice: "")
    }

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
                    guard success else { return }
                    guard let self, !self.stopped else {
                        // Stopped while the route picker was up: release the AirPods again.
                        if WatchAudio.activeCount <= 0 {
                            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                        }
                        return
                    }
                    guard !self.active else { return }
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
        observeInterruptions()
        WatchAudio.warmUp()
    }

    func stop() {
        stopped = true
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        sequencer.cancel()
        lineDone = nil
        currentLine = nil
        synthesizer.stopSpeaking(at: .immediate)
        clipPlayer?.stop()
        clipPlayer = nil
        stopTrack()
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
        userPaused = true
        sequencer.pause()
        if synthesizer.isSpeaking { synthesizer.pauseSpeaking(at: .word) }
        if let clip = clipPlayer, clip.isPlaying { clip.pause() } else { clipPlayer = nil }
        if let track = trackPlayer, track.isPlaying { track.pause() }
        players.removeAll { !$0.isPlaying }
        players.forEach { $0.pause() }
    }

    func resume() {
        userPaused = false
        if synthesizer.isPaused { synthesizer.continueSpeaking() }
        clipPlayer?.play()
        if let track = trackPlayer, !track.isPlaying { track.play() }
        players.forEach { $0.play() }
        sequencer.resume()
    }

    // MARK: Voice

    /// Speaks a line sentence by sentence – with the phone's clips where they are here (same voice as on the
    /// iPhone, e.g. Dallin), otherwise with the Apple voice. Counts follow their beat.
    /// A line that is still running stops first, like on the phone, so the voice stays on the timeline.
    /// `completion` runs once the whole line has been played (right away when the voice is off) – never when
    /// another line interrupts it or the audio stops.
    func speak(_ item: SpeechItem, gain: Float = 1, completion: (() -> Void)? = nil) {
        guard isEnabled, WatchSound.voice, !voiceMuted else {
            completion?()
            return
        }
        interruptSpeech(immediately: true)
        let steps = SpeechScript.steps(item.text, style: item.style)
        sequencer.run(steps, speak: { [weak self] text, done in
            self?.speakLine(text, style: item.style, gain: gain, done: done)
        }, onFinish: {
            completion?()
        })
    }

    /// The line would be heard in the routine's own voice: the phone's clips are here for all of it – or no phone voice
    /// is set up and the Apple voice says everything anyway. A countdown number in a second voice sounds wrong.
    func speaksInOwnVoice(_ item: SpeechItem) -> Bool {
        guard let voiceID, let setup else { return true }
        return SpeechScript.steps(item.text, style: item.style).allSatisfy { step in
            guard let text = step.text else { return true }
            return WatchBridge.clipURL(named: setup.clipFileName(text: text, style: item.style, voiceID: voiceID)) != nil
        }
    }

    private func speakLine(_ text: String, style: VoiceStyle, gain: Float, done: @escaping () -> Void) {
        lineDone = done
        if let voiceID, let setup, let url = WatchBridge.clipURL(named: setup.clipFileName(text: text, style: style, voiceID: voiceID)) {
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.delegate = lineDelegate
                player.volume = volume * gain
                player.prepareToPlay()
                // A clip that doesn't start (e.g. while the audio route changes) would never report its end and
                // hold up the guidance – the Apple voice says it instead.
                if player.play() {
                    clipPlayer = player
                    currentLine = player
                    return
                }
                print("[Maria] Watch clip didn't start – Apple voice instead")
            } catch {
                print("[Maria] Watch clip failed: \(error)")
            }
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (style.appleSpeechRate / 0.5)
        // Pitch shifts make the compact watch voices sound artificial – keep the natural pitch.
        utterance.pitchMultiplier = 1
        utterance.volume = volume * gain
        utterance.voice = voice
        currentLine = utterance
        synthesizer.speak(utterance)
    }

    private func lineFinished(_ finished: AnyObject) {
        // A late report from a line that was interrupted – the next line is already playing.
        guard let currentLine, currentLine === finished else { return }
        self.currentLine = nil
        clipPlayer = nil
        let done = lineDone
        lineDone = nil
        done?()
    }

    /// Stops a line that is still being spoken, e.g. when the next segment starts early.
    func interruptSpeech(immediately: Bool = false) {
        sequencer.cancel()
        lineDone = nil
        currentLine = nil
        if synthesizer.isSpeaking || synthesizer.isPaused { synthesizer.stopSpeaking(at: immediately ? .immediate : .word) }
        clipPlayer?.stop()
        clipPlayer = nil
    }

    /// A new volume (0.1 … 1) from the next line on – the line and recording playing now follow right away.
    /// Kept for the next sessions too, like the slider in Settings.
    func setVolume(_ value: Float) {
        let level = min(1, max(0.1, value))
        guard level != volume else { return }
        volume = level
        UserDefaults.standard.set(Double(level), forKey: WatchSound.volumeKey)
        clipPlayer?.volume = level
        trackPlayer?.volume = level
    }

    // MARK: Recordings

    /// Plays one of your recordings (routine incantations) and calls `completion` when it has played to the end –
    /// not after `stopTrack` or `stop`. false when it can't play (sound off, unreadable file).
    @discardableResult
    func playTrack(_ url: URL, gain: Float = 1, completion: @escaping () -> Void) -> Bool {
        guard isEnabled else { return false }
        stopTrack()
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = trackDelegate
            player.volume = volume * gain
            player.prepareToPlay()
            guard player.play() else { return false }
            trackPlayer = player
            trackDone = completion
            return true
        } catch {
            print("[Maria] Watch recording failed: \(error)")
            return false
        }
    }

    func stopTrack() {
        trackDone = nil
        trackPlayer?.stop()
        trackPlayer = nil
    }

    private func trackFinished(_ finished: AnyObject) {
        // A late report from a recording that was replaced or stopped – not the one playing now.
        guard let player = trackPlayer, player === finished else { return }
        trackPlayer = nil
        let done = trackDone
        trackDone = nil
        done?()
    }

    // MARK: Interruptions

    /// A call, Siri or an alarm pauses the players; when it is over, the line or recording goes on – otherwise
    /// the voice would wait for a line that never finishes (and a recording step would never end).
    private func observeInterruptions() {
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.interruptionEnded()
            }
        }
    }

    private func interruptionEnded() {
        guard active, !stopped, !userPaused else { return }
        if !WatchSound.headphones {
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        if let clip = clipPlayer, !clip.isPlaying { clip.play() }
        if let track = trackPlayer, !track.isPlaying { track.play() }
        if synthesizer.isPaused { synthesizer.continueSpeaking() }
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

    /// The countdown of a timer or challenge (cold shower, plank): a soft tick every 10 seconds, a short beep a
    /// second at the end when the voice is off. They play with the screen dark too and don't need the breath chimes.
    enum Tick: String { case soft, count }

    func tick(_ tick: Tick) {
        guard isEnabled else { return }
        play(WatchAudio.file(named: "watch-tick-\(tick.rawValue)") { WatchAudio.renderTick(tick) }, gain: tick == .soft ? 0.5 : 0.85)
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

    /// The phone's bowls (220 / 330 / 196 Hz) a fifth higher: the watch speaker can't carry the low fundamental,
    /// but a full octave up sounded thin and tinny. Same decay as the phone, slightly darker strike.
    nonisolated static func render(_ bell: BellSound) -> [Float] {
        switch bell {
        case .strike: return BellSynth.render(fundamental: 330, duration: 7, sampleRate: sampleRate, brightness: 0.75)
        case .soft: return BellSynth.render(fundamental: 495, duration: 5, sampleRate: sampleRate, brightness: 0.45)
        case .closing:
            let one = BellSynth.render(fundamental: 294, duration: 8, sampleRate: sampleRate, brightness: 0.75)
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
        case .inhale: frequency = 784.0
        case .exhale: frequency = 587.3
        case .hold: frequency = 659.3
        }
        return BellSynth.chime(frequency: frequency, duration: 1.1, sampleRate: sampleRate)
    }

    nonisolated static func renderTick(_ tick: Tick) -> [Float] {
        switch tick {
        case .soft: return BellSynth.chime(frequency: 1_318.5, duration: 0.35, sampleRate: sampleRate)
        case .count: return BellSynth.chime(frequency: 880, duration: 0.45, sampleRate: sampleRate)
        }
    }

    /// Pre-renders the sounds in the background so the first strike has no delay.
    nonisolated static func warmUp() {
        Task.detached(priority: .utility) {
            // Sounds from earlier versions (an octave higher) are no longer used.
            let fm = FileManager.default
            if let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("MariaSounds", isDirectory: true),
               let old = try? fm.contentsOfDirectory(atPath: dir.path) {
                for name in old where name.hasSuffix("-v1.wav") { try? fm.removeItem(at: dir.appendingPathComponent(name)) }
            }
            for bell in BellSound.allCases {
                _ = file(named: "watch-bell-\(bell.rawValue)") { render(bell) }
            }
            for chime in [Chime.inhale, .exhale, .hold] {
                _ = file(named: "watch-chime-\(chime.rawValue)") { renderChime(chime) }
            }
            for tick in [Tick.soft, .count] {
                _ = file(named: "watch-tick-\(tick.rawValue)") { renderTick(tick) }
            }
        }
    }

    nonisolated static func file(named name: String, render: () -> [Float]) -> URL? {
        let fm = FileManager.default
        guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("MariaSounds", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name)-v2.wav")
        if fm.fileExists(atPath: url.path) { return url }
        do {
            try WAV.encode(render(), sampleRate: Int(sampleRate)).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

/// Reports when a spoken line (Apple voice or clip) or a recording has finished – and which one.
private final class WatchLineDelegate: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    var onFinish: ((AnyObject) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinish?(utterance)
    }

    /// Cancelled by the system (not by us – our own stops clear the line first): the line is over.
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onFinish?(utterance)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish?(player)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        onFinish?(player)
    }
}
