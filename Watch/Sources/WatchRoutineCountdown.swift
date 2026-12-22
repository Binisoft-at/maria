import WatchKit
import MariaCore

/// The countdown before a timer's or a challenge's goal (`GoalCountdown`) on the wrist: what you feel each moment –
/// with the screen dark (Theater Mode) or the wrist down too.
@MainActor
enum CountdownHaptics {
    static func play(_ haptic: GoalCountdownCue.Haptic) {
        let device = WKInterfaceDevice.current()
        switch haptic {
        case .tenMark: device.play(.directionDown)
        case .lastTen: device.play(.notification)
        case .second: device.play(.start)
        }
    }
}
