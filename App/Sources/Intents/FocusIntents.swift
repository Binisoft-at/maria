import AppIntents
import MariaCore

/// Starts a work block without opening the app ("Start a focus block in Maria" from Siri, a shortcut or the
/// Action button): Maria calls you for the right Ultra-Rest break when it ends.
struct FocusBlockIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Focus Block"
    static let description = IntentDescription("Starts a work block; Maria calls you for the right Ultra-Rest break afterwards.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // The app's own timer, so the app shows the block at once; a stand-alone one only if the app model isn't
        // connected (it reads and writes the same saved state).
        let focus = IntentBridge.app?.focus ?? FocusTimer()
        if case .working(let ends, _) = focus.state {
            let time = ends.formatted(date: .omitted, time: .shortened)
            return .result(dialog: "\(tr("A focus block is already running – until \(time).", "Ein Fokusblock läuft bereits – bis \(time)."))")
        }
        focus.start()
        if case .working(let ends, _) = focus.state {
            // `start` schedules the break call; the app may be suspended as soon as the intent returns, so it waits
            // until the call is queued.
            _ = await NotificationService.shared.waitForFocusEnd()
            let time = ends.formatted(date: .omitted, time: .shortened)
            return .result(dialog: "\(tr("Focus block started – until \(time). Maria calls you for the break.", "Fokusblock gestartet – bis \(time). Maria ruft dich zur Pause."))")
        }
        return .result(dialog: "\(tr("Focus block started.", "Fokusblock gestartet."))")
    }
}
