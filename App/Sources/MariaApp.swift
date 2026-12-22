import SwiftUI
import SwiftData
import MariaCore

@main
struct MariaApp: App {
    @State private var app: AppModel
    private let container: ModelContainer

    init() {
        Prefs.registerDefaults()
        LanguageSync.apply()
        SyncMonitor.shared.start()
        // The notification delegate must exist before launch finishes, or a tap that launched the app is lost.
        NotificationService.shared.configure()
        let model = AppModel()
        _app = State(initialValue: model)
        container = MariaStore.shared
        // Day files for Thalia (App Group), rebuilt from the synced store – not in demo or screenshot runs.
        ThaliaSync.shared.start(container: container)
        // Intents, notifications and alarms reach this app model; Siri and Spotlight learn the library (not in demo or
        // screenshot runs).
        SystemIntegration.start(app: model, container: container)
        #if os(iOS)
        // Widgets, Smart Stack and the watch's complications read a small snapshot in the App Group.
        WidgetSnapshotWriter.shared.start(container: container)
        // A Live Activity left from a run that ended with the app (crash, force quit) goes away.
        LiveActivityController.shared.endOrphans()
        #endif
        BellPlayer.warmUp()
        #if os(iOS)
        Self.styleNavigationTitles()
        WatchBridge.shared.activate()
        // The routine goes to the watch right after the first frame (RootView.startUp) – encoding it here held up launch.
        model.voice.syncToWatch()
        #endif
    }

    #if os(iOS)
    /// New York for navigation titles, so Library, Journal and Search share the serif voice of Today.
    private static func styleNavigationTitles() {
        func serif(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
            return UIFont(descriptor: descriptor, size: size)
        }
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: serif(34, .semibold)]
        bar.titleTextAttributes = [.font: serif(17, .semibold)]
    }
    #endif

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(app)
                .environment(\.locale, AppLanguage.current.locale)
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1180, height: 800)
        .commands { MariaCommands(app: app, container: container) }
        #endif

        #if os(macOS)
        Settings {
            SettingsView(embedded: true)
                .environment(app)
                .modelContainer(container)
                .frame(width: 580, height: 720)
        }

        MenuBarExtra {
            MenuBarPanel()
                .environment(app)
                .modelContainer(container)
        } label: {
            Label("Maria", systemImage: "leaf")
        }
        .menuBarExtraStyle(.window)
        #endif
    }
}

#if os(macOS)
struct MariaCommands: Commands {
    let app: AppModel
    let container: ModelContainer

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Guided Session") { app.present(.newPractice(.meditation)) }
                .keyboardShortcut("n", modifiers: .command)
            Button("New Break Protocol") { app.present(.newPractice(.breakProtocol)) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Import from AI…") { app.present(.aiPrompt(nil)) }
                .keyboardShortcut("i", modifiers: .command)
            Button("Log a Session…") { app.present(.logEntry(nil)) }
                .keyboardShortcut("l", modifiers: .command)
        }
        CommandMenu("Practice") {
            Button("Check In…") { app.present(.checkIn) }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button("Short Ultra-Rest Break") { app.startPractice(externalID: "ultra-rest-short", context: container.mainContext) }
                .keyboardShortcut("1", modifiers: .command)
            Button("Long Ultra-Rest Break") { app.startPractice(externalID: "ultra-rest-long", context: container.mainContext) }
                .keyboardShortcut("2", modifiers: .command)
            Button("Breathe…") { app.present(.breathe) }
                .keyboardShortcut("b", modifiers: .command)
            Button("Silent Timer…") { app.present(.timer) }
                .keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
            Button("Start Focus Block") { app.focus.start() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Stop Focus Block") { app.focus.stop() }
        }
        CommandGroup(replacing: .help) {
            Button("Maria Guide") { app.present(.guide) }
        }
    }
}

/// Menu bar panel: focus block countdown and one-click breaks while working.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Maria").font(.headline)
            FocusCycleCard()
            Divider()
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    panelButton("Short break", "cup.and.saucer") { start("ultra-rest-short") }
                    panelButton("Long break", "cup.and.saucer.fill") { start("ultra-rest-long") }
                }
                GridRow {
                    panelButton("Breathe", "wind") { open(); app.present(.breathe) }
                    panelButton("Timer", "timer") { open(); app.present(.timer) }
                }
            }
            if let player = app.player, player.isActive {
                Divider()
                HStack {
                    Text(player.spec.title).font(.subheadline).lineLimit(1)
                    Spacer()
                    Button { player.togglePlay() } label: { Image(systemName: player.phase == .playing ? "pause.fill" : "play.fill") }
                    Button { open(); app.isPlayerPresented = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                }
            }
            Divider()
            Button("Open Maria") { open() }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func panelButton(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
    }

    private func open() {
        openWindow(id: "main")
        NSApplication.shared.activate()
    }

    private func start(_ id: String) {
        open()
        app.startPractice(externalID: id, context: context)
    }
}
#endif
