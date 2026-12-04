import AVFoundation
import MariaCore

/// Plays synthesized bowls and breathing chimes. Sounds are rendered once and cached as WAV.
@MainActor
final class BellPlayer: NSObject {
    enum Chime: String { case inhale, exhale, hold }

    private var players: [AVAudioPlayer] = []
    private var pausedPlayers: [AVAudioPlayer] = []
    var volume: Float = 0.7

    func ring(_ bell: BellSound) {
        play(url: BellPlayer.file(named: "bell-\(bell.rawValue)") { BellSynth.sound(bell) })
    }

    func chime(_ chime: Chime) {
        let frequency: Double
        switch chime {
        case .inhale: frequency = 523.25
        case .exhale: frequency = 392.0
        case .hold: frequency = 440.0
        }
        play(url: BellPlayer.file(named: "chime-\(chime.rawValue)") { BellSynth.chime(frequency: frequency) }, gain: 0.35)
    }

    /// Pre-renders all sounds so the first strike has no delay.
    static func warmUp() {
        Task.detached(priority: .utility) {
            for bell in BellSound.allCases {
                _ = file(named: "bell-\(bell.rawValue)") { BellSynth.sound(bell) }
            }
            _ = file(named: "chime-inhale") { BellSynth.chime(frequency: 523.25) }
            _ = file(named: "chime-exhale") { BellSynth.chime(frequency: 392.0) }
            _ = file(named: "chime-hold") { BellSynth.chime(frequency: 440.0) }
        }
    }

    func stopAll() {
        players.forEach { $0.stop() }
        players.removeAll()
        pausedPlayers.removeAll()
    }

    /// Pauses only sounds that are still ringing, so resuming never replays finished bells.
    func pauseAll() {
        players.removeAll { !$0.isPlaying }
        pausedPlayers = players
        pausedPlayers.forEach { $0.pause() }
    }

    func resumeAll() {
        pausedPlayers.forEach { $0.play() }
        pausedPlayers.removeAll()
    }

    private func play(url: URL?, gain: Float = 1) {
        guard let url else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = volume * gain
            player.prepareToPlay()
            player.play()
            players.removeAll { !$0.isPlaying }
            players.append(player)
        } catch {
            print("[Maria] Bell playback failed: \(error)")
        }
    }

    nonisolated static func file(named name: String, render: () -> [Float]) -> URL? {
        let fm = FileManager.default
        guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("MariaSounds", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name)-v1.wav")
        if fm.fileExists(atPath: url.path) { return url }
        let data = WAV.encode(render())
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
