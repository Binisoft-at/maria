import Foundation
import MediaPlayer

/// Lock screen / Control Center / AirPods controls for the running session.
@MainActor
final class NowPlaying {
    struct Handlers {
        var play: () -> Void
        var pause: () -> Void
        var next: () -> Void
        var previous: () -> Void
    }

    private var targets: [(MPRemoteCommand, Any)] = []

    func activate(_ handlers: Handlers) {
        deactivate()
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ action: @escaping () -> Void) {
            command.isEnabled = true
            let token = command.addTarget { _ in
                Task { @MainActor in action() }
                return .success
            }
            targets.append((command, token))
        }
        add(center.playCommand, handlers.play)
        add(center.pauseCommand, handlers.pause)
        add(center.togglePlayPauseCommand) { [weak self] in
            guard self != nil else { return }
            if MPNowPlayingInfoCenter.default().playbackState == .playing { handlers.pause() } else { handlers.play() }
        }
        add(center.nextTrackCommand, handlers.next)
        add(center.previousTrackCommand, handlers.previous)
    }

    func update(title: String, subtitle: String, duration: TimeInterval, elapsed: TimeInterval, playing: Bool) {
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: subtitle.isEmpty ? "Maria" : subtitle,
            MPMediaItemPropertyAlbumTitle: "Maria",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }

    func deactivate() {
        for (command, token) in targets { command.removeTarget(token) }
        targets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}
