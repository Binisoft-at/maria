import AVFoundation
import MariaCore

/// Real-time procedural ambience (rain, ocean, drone …) via AVAudioEngine + AVAudioSourceNode.
///
/// Created with every player and routine (on the tap that opens them) – but the audio graph, whose output node sets
/// up the audio hardware, is only built when the first sound is set or started (`wireIfNeeded`), not on that tap.
@MainActor
final class AmbientEngine {
    private let engine = AVAudioEngine()
    private let mixer = AVAudioMixerNode()
    /// The mixer is attached and connected to the output.
    private var isWired = false
    private var source: AVAudioSourceNode?
    private(set) var soundscape: Soundscape = .silence
    private var baseVolume: Float = 0.45
    private var ducked = false
    private var fadeTask: Task<Void, Never>?
    /// Builds a soundscape whose generator takes a moment to set up (singing bowls) off the main thread.
    private var buildTask: Task<Void, Never>?
    /// True while a session wants ambience; used to restart after audio route changes.
    private var shouldRun = false
    private var configObserver: NSObjectProtocol?

    init() {}

    private func wireIfNeeded() {
        guard !isWired else { return }
        isWired = true
        engine.attach(mixer)
        engine.connect(mixer, to: engine.mainMixerNode, format: nil)
        mixer.outputVolume = 0
    }

    var volume: Float {
        get { baseVolume }
        set {
            baseVolume = max(0, min(1, newValue))
            applyVolume(animated: true)
        }
    }

    func start(_ soundscape: Soundscape) {
        shouldRun = true
        wireIfNeeded()
        observeConfigurationChanges()
        AudioSessionManager.activate()
        setSoundscape(soundscape)
        if !engine.isRunning {
            do {
                engine.prepare()
                try engine.start()
            } catch {
                print("[Maria] Audio engine failed to start: \(error)")
            }
        }
        applyVolume(animated: true)
    }

    func setSoundscape(_ kind: Soundscape) {
        guard kind != soundscape || (source == nil && buildTask == nil) else { return }
        wireIfNeeded()
        soundscape = kind
        buildTask?.cancel()
        buildTask = nil
        let outputRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = outputRate > 0 ? outputRate : 44_100
        guard kind == .bowls else {
            install(AmbientEngine.makeSourceNode(generator: SoundscapeGenerator(kind: kind, sampleRate: sampleRate), sampleRate: sampleRate), sampleRate: sampleRate)
            return
        }
        // The bowls are rendered up front (several seconds of audio each) – that would freeze the screen for a moment.
        // The previous sound keeps playing until they are ready.
        buildTask = Task { @MainActor [weak self] in
            let box = await Task.detached(priority: .userInitiated) {
                GeneratorBox(SoundscapeGenerator(kind: kind, sampleRate: sampleRate))
            }.value
            guard let self, !Task.isCancelled, self.soundscape == kind else { return }
            self.buildTask = nil
            self.install(AmbientEngine.makeSourceNode(generator: box.generator, sampleRate: sampleRate), sampleRate: sampleRate)
        }
    }

    private func install(_ node: AVAudioSourceNode, sampleRate: Double) {
        let old = source
        // Nothing was playing yet: fade the new sound in instead of starting at full volume.
        if old == nil { mixer.outputVolume = 0 }
        engine.attach(node)
        engine.connect(node, to: mixer, format: AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2))
        source = node
        if let old {
            engine.disconnectNodeOutput(old)
            engine.detach(old)
        }
        applyVolume(animated: true)
    }

    /// Lowers the ambience while the voice speaks.
    func duck(_ on: Bool) {
        guard on != ducked else { return }
        ducked = on
        applyVolume(animated: true)
    }

    func pause() {
        shouldRun = false
        guard isWired else { return }
        engine.pause()
    }

    func resume() {
        shouldRun = true
        // Never started: nothing to resume (a sound starts with `start`).
        guard isWired, !engine.isRunning else { return }
        AudioSessionManager.activate()
        try? engine.start()
    }

    func stop() {
        shouldRun = false
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
        }
        fadeTask?.cancel()
        buildTask?.cancel()
        buildTask = nil
        guard isWired else {
            soundscape = .silence
            return
        }
        mixer.outputVolume = 0
        engine.stop()
        if let source {
            engine.disconnectNodeOutput(source)
            engine.detach(source)
        }
        source = nil
        soundscape = .silence
    }

    /// AirPods connecting/disconnecting or a sample-rate change stops AVAudioEngine; restart it.
    private func observeConfigurationChanges() {
        guard configObserver == nil else { return }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartAfterConfigurationChange() }
        }
    }

    private func restartAfterConfigurationChange() {
        guard shouldRun, isWired, !engine.isRunning else { return }
        AudioSessionManager.activate()
        engine.prepare()
        do {
            try engine.start()
        } catch {
            print("[Maria] Could not restart the audio engine after a route change: \(error)")
        }
    }

    private func applyVolume(animated: Bool) {
        // Not built yet: the volume is applied when the first sound starts.
        guard isWired else { return }
        let target = soundscape == .silence ? 0 : baseVolume * (ducked ? 0.45 : 1)
        fadeTask?.cancel()
        guard animated else {
            mixer.outputVolume = target
            return
        }
        let start = mixer.outputVolume
        fadeTask = Task { @MainActor [weak self] in
            let steps = 20
            for step in 1...steps {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: 40_000_000)
                self?.mixer.outputVolume = start + (target - start) * Float(step) / Float(steps)
            }
        }
    }

    /// Built outside the main actor so the render block is never treated as main-actor isolated.
    nonisolated private static func makeSourceNode(generator: SoundscapeGenerator, sampleRate: Double) -> AVAudioSourceNode {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        return AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            if buffers.count >= 2,
               let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
               let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) {
                generator.render(left: left, right: right, frames: frames)
            } else if buffers.count == 1, let mono = buffers[0].mData?.assumingMemoryBound(to: Float.self) {
                generator.render(left: mono, right: mono, frames: frames)
            }
            return noErr
        }
    }
}

/// Hands a generator built on a background thread to the main actor; from then on only the render block uses it.
private final class GeneratorBox: @unchecked Sendable {
    let generator: SoundscapeGenerator
    init(_ generator: SoundscapeGenerator) { self.generator = generator }
}

/// iOS audio session handling (no-op on macOS).
enum AudioSessionManager {
    /// A routine step plays a playlist in the Music app: Maria's sounds must mix with it, not stop it.
    nonisolated(unsafe) static var mixWithMusicApp = false

    #if os(iOS)
    /// The options the session was last activated with – nil when it isn't known to be active (never activated,
    /// deactivated, interrupted, or the media services restarted).
    nonisolated(unsafe) private static var activeOptions: AVAudioSession.CategoryOptions?
    nonisolated(unsafe) private static var observers: [NSObjectProtocol] = []
    #endif

    /// Called for every spoken line and breath cue (every few seconds). `setCategory` and `setActive` are synchronous
    /// calls to the audio server, so they only run when something changed.
    static func activate() {
        #if os(iOS)
        observeSessionChanges()
        let session = AVAudioSession.sharedInstance()
        let mix = UserDefaults.standard.bool(forKey: Prefs.mixWithOthers) || mixWithMusicApp
        let options: AVAudioSession.CategoryOptions = mix ? [.mixWithOthers] : []
        if let activeOptions, activeOptions == options, session.category == .playback, session.categoryOptions == options {
            return
        }
        do {
            try session.setCategory(.playback, mode: .default, options: options)
            try session.setActive(true)
            activeOptions = options
        } catch {
            activeOptions = nil
            print("[Maria] Audio session error: \(error)")
        }
        #endif
    }

    static func deactivate() {
        #if os(iOS)
        activeOptions = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }

    #if os(iOS)
    /// An interruption (a call, another app's audio) or a media-server restart deactivates the session without
    /// asking: the next `activate` has to set it up again.
    private static func observeSessionChanges() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if type == AVAudioSession.InterruptionType.began.rawValue { activeOptions = nil }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            activeOptions = nil
        })
    }
    #endif
}
