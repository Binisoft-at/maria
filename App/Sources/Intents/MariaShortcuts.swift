import AppIntents

/// Siri phrases and the Shortcuts app's Maria actions. English phrases live here; the German ones in
/// App/Resources/AppShortcuts.xcstrings (Siri only takes another language's phrases from that catalog).
/// Apple allows ten App Shortcuts – these are nine.
///
/// Phrases with a practice or routine in them only know the names Siri was told: `SystemIntegration` calls
/// `updateAppShortcutParameters()` after launch and whenever the library or the routines change.
struct MariaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRoutineIntent(),
            phrases: [
                "Start my morning routine in \(.applicationName)",
                "Start the morning routine with \(.applicationName)",
                "Good morning \(.applicationName)",
            ],
            shortTitle: "Morning Routine",
            systemImageName: "sunrise"
        )
        AppShortcut(
            intent: StartPracticeIntent(),
            phrases: [
                "Start \(\.$practice) in \(.applicationName)",
                "Play \(\.$practice) with \(.applicationName)",
            ],
            shortTitle: "Start Practice",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: StartRoutineItemIntent(),
            phrases: [
                "Pray \(\.$routine) with \(.applicationName)",
                "Start \(\.$routine) with \(.applicationName)",
            ],
            shortTitle: "Prayer or Routine",
            systemImageName: "hands.sparkles"
        )
        AppShortcut(
            intent: BreatheIntent(),
            phrases: [
                "Breathe with \(.applicationName)",
                "Start a breathing exercise in \(.applicationName)",
            ],
            shortTitle: "Breathe",
            systemImageName: "wind"
        )
        AppShortcut(
            intent: StartBreakIntent(),
            phrases: [
                "Start a break in \(.applicationName)",
                "Take an Ultra-Rest break with \(.applicationName)",
            ],
            shortTitle: "Ultra-Rest Break",
            systemImageName: "cup.and.saucer"
        )
        AppShortcut(
            intent: FocusBlockIntent(),
            phrases: [
                "Start a focus block in \(.applicationName)",
                "Focus with \(.applicationName)",
            ],
            shortTitle: "Focus Block",
            systemImageName: "scope"
        )
        AppShortcut(
            intent: CheckInIntent(),
            phrases: [
                "Check in with \(.applicationName)",
                "Start a check-in in \(.applicationName)",
            ],
            shortTitle: "Check In",
            systemImageName: "heart.text.square"
        )
        AppShortcut(
            intent: LogMoodIntent(),
            phrases: [
                "Log my mood in \(.applicationName)",
                "Log my mood as \(\.$mood) in \(.applicationName)",
            ],
            shortTitle: "Log Mood",
            systemImageName: "face.smiling"
        )
        AppShortcut(
            intent: TodayMinutesIntent(),
            phrases: [
                "How long did I meditate today in \(.applicationName)",
                "Show my mindful minutes in \(.applicationName)",
            ],
            shortTitle: "Mindful Minutes",
            systemImageName: "chart.bar"
        )
    }
}
