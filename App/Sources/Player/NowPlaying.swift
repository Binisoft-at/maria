import Foundation
import MediaPlayer

/// Lock screen / Control Center / AirPods controls for the running session.
@MainActor
final class NowPlaying {
    struct Handlers {
        var play: () -> Void
        var pause: () -> Void
        /// AirPods / headphone button: decided by the session itself, not by the last published state.
        var toggle: () -> Void
        var next: () -> Void
        var previous: () -> Void
        /// Dragging the time slider on the lock screen or in Control Center.
        var seek: (TimeInterval) -> Void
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
        add(center.togglePlayPauseCommand, handlers.toggle)
        add(center.nextTrackCommand, handlers.next)
        add(center.previousTrackCommand, handlers.previous)
        let seek = handlers.seek
        let position = center.changePlaybackPositionCommand
        position.isEnabled = true
        let token = position.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = event.positionTime
            Task { @MainActor in seek(time) }
            return .success
        }
        targets.append((position, token))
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
        // Only sessions can be scrubbed – the morning routine registers its own commands without it.
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}
