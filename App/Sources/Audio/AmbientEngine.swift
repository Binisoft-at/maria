import AVFoundation
import MariaCore

/// Real-time procedural ambience (rain, ocean, drone …) via AVAudioEngine + AVAudioSourceNode.
@MainActor
final class AmbientEngine {
    private let engine = AVAudioEngine()
    private let mixer = AVAudioMixerNode()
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

    init() {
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
        engine.pause()
    }

    func resume() {
        shouldRun = true
        guard !engine.isRunning else { return }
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
        guard shouldRun, !engine.isRunning else { return }
        AudioSessionManager.activate()
        engine.prepare()
        do {
            try engine.start()
        } catch {
            print("[Maria] Could not restart the audio engine after a route change: \(error)")
        }
    }

    private func applyVolume(animated: Bool) {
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

    static func activate() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        let mix = UserDefaults.standard.bool(forKey: Prefs.mixWithOthers) || mixWithMusicApp
        do {
            try session.setCategory(.playback, mode: .default, options: mix ? [.mixWithOthers] : [])
            try session.setActive(true)
        } catch {
            print("[Maria] Audio session error: \(error)")
        }
        #endif
    }

    static func deactivate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }
}
