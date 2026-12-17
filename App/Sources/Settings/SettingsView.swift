import SwiftUI
import SwiftData
import AVFoundation
import MariaCore

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    var embedded = false

    var body: some View {
        NavigationStack {
            SettingsForm()
                .navigationTitle("Settings")
                .inlineNavigationTitle()
                .toolbar {
                    if !embedded {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
                }
        }
    }
}

struct SettingsForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Query(sort: \Reminder.hour) private var reminders: [Reminder]
    @Query(filter: #Predicate<Practice> { !$0.isArchived }, sort: \Practice.title) private var practices: [Practice]

    @AppStorage(Prefs.voiceProvider) private var provider = "elevenlabs"
    @AppStorage(Prefs.defaultVoiceChoice) private var defaultChoice = "primary"
    @AppStorage(Prefs.ambientVolume) private var ambientVolume = 0.45
    @AppStorage(Prefs.voiceVolume) private var voiceVolume = 1.0
    @AppStorage(Prefs.bellVolume) private var bellVolume = 0.7
    @AppStorage(Prefs.mixWithOthers) private var mixWithOthers = false
    @AppStorage(Prefs.breathChimes) private var breathChimes = true
    @AppStorage(Prefs.moodCheckIn) private var moodCheckIn = true
    @AppStorage(Prefs.haptics) private var haptics = true
    @AppStorage(Prefs.countdown) private var countdown = 3
    @AppStorage(Prefs.autoDim) private var autoDim = true
    @AppStorage(Prefs.captions) private var captions = true
    @AppStorage(Prefs.healthEnabled) private var healthEnabled = false
    @AppStorage(Prefs.dailyGoalMinutes) private var dailyGoal = 15
    @AppStorage(Prefs.appearance) private var appearance = "system"
    @AppStorage(Prefs.focusWorkMinutes) private var workMinutes = 50
    @AppStorage(Prefs.focusBlocks) private var focusBlocks = 2
    @AppStorage(Prefs.focusShortID) private var shortID = "ultra-rest-short"
    @AppStorage(Prefs.focusLongID) private var longID = "ultra-rest-long"
    @AppStorage(Prefs.onboardingDone) private var onboardingDone = true

    @State private var keyDraft = ""
    @State private var manualVoiceID = ""
    @State private var testing = false
    @State private var cacheText = ""
    @State private var showRestoreConfirm = false
    @State private var confirmRemoveKey = false
    @State private var confirmClearCache = false
    /// Notifications are off for Maria in the system settings – reminders can't appear.
    @State private var notificationsDenied = false

    var body: some View {
        Form {
            voiceSection
            soundSection
            sessionSection
            Section {
                NavigationLink {
                    RoutineEditorView()
                } label: {
                    Label { Text(verbatim: tr("Morning routine", "Morgenroutine")) } icon: { Image(systemName: "sunrise") }
                }
                NavigationLink {
                    PrayerListView()
                } label: {
                    Label { Text(verbatim: tr("Prayers", "Gebete")) } icon: { Image(systemName: "hands.sparkles") }
                }
                NavigationLink {
                    IncantationListView()
                } label: {
                    Label { Text(verbatim: tr("Incantations", "Incantations")) } icon: { Image(systemName: "megaphone") }
                }
            } footer: {
                Text(verbatim: tr("Steps, music, voice and reminder – start it from Today, Siri or after your alarm. Prayers and incantations: each one starts on its own.",
                                  "Schritte, Musik, Stimme und Erinnerung – starten über Heute, Siri oder nach dem Wecker. Gebete und Incantations: jede startet für sich."))
            }
            focusSection
            remindersSection
            #if os(iOS)
            Section {
                Toggle("Save sessions as mindful minutes", isOn: $healthEnabled)
                    .onChange(of: healthEnabled) { _, on in
                        if on { Task { _ = await HealthService.shared.requestAuthorization() } }
                    }
                StateOfMindToggle()
            } header: { Text("Apple Health") } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Maria writes mindful minutes to Apple Health. Health data is never stored in iCloud by Maria.")
                    Text(verbatim: StateOfMindToggle.footer)
                }
            }
            #endif
            languageSection
            Section("Goal & look") {
                Stepper(value: $dailyGoal, in: 1...180) { Text("Daily goal: \(dailyGoal) min") }
                Picker("Appearance", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            }
            syncSection
            ThaliaSettingsSection()
            dataSection
            Section("About") {
                Button { app.sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.sheet = .guide } } label: {
                    Label("Guide & tutorial", systemImage: "book")
                }
                Button { onboardingDone = false } label: { Label("Show welcome again", systemImage: "sparkles") }
                LabeledContent("Version", value: AppConfig.version)
                #if DEBUG
                Button("Initialize iCloud schema (development)") {
                    do {
                        try CloudKitSchemaInitializer.run()
                        app.show("Schema sent to CloudKit Development – now deploy it in the CloudKit Console")
                    } catch {
                        app.show("Schema init failed: \(error.localizedDescription)")
                    }
                }
                #endif
            }
        }
        .formStyle(.grouped)
        .onAppear { cacheText = app.voice.cacheSizeText }
        .onChange(of: provider) { _, _ in app.voice.syncToWatch() }
        .onChange(of: defaultChoice) { _, _ in app.voice.syncToWatch() }
        .task { if app.voice.hasAPIKey && app.voice.voices.isEmpty { await app.voice.refreshAccount() } }
        .confirmationDialog("Restore all built-in practices?", isPresented: $showRestoreConfirm) {
            Button("Restore") { restoreBuiltIns() }
        } message: {
            Text("Hidden built-ins come back. Practices you edited stay as they are.")
        }
        // Again after a visit to the system settings (the app becomes active then).
        .task(id: scenePhase) { notificationsDenied = await NotificationService.shared.isDenied() }
    }

    // MARK: Language

    @State private var language = AppLanguage.chosen?.rawValue ?? "auto"

    private var languageSection: some View {
        Section {
            Picker("Language", selection: $language) {
                Text("Automatic").tag("auto")
                ForEach(AppLanguage.allCases) { Text($0.name).tag($0.rawValue) }
            }
            .onChange(of: language) { _, value in
                AppLanguage.chosen = AppLanguage(rawValue: value)
                LanguageSync.apply(userChoice: true)
                LibraryService.seedIfNeeded(context)
                app.voice.syncToWatch()
                Task { await app.voice.prepareWatchPhrases() }
            }
        } header: {
            Text("Language · Sprache")
        } footer: {
            Text("Practices, voice and the watch switch right away; the rest of the app after the next start. Practices you edited stay as they are.")
        }
    }

    // MARK: Voice

    private var voiceSection: some View {
        Section {
            Picker("Voice engine", selection: $provider) {
                Text("ElevenLabs").tag("elevenlabs")
                Text("Apple (offline, free)").tag("apple")
            }
            .pickerStyle(.segmented)
            if provider == "elevenlabs" {
                if app.voice.hasAPIKey {
                    LabeledContent("API key", value: app.voice.maskedKey)
                    if let sub = app.voice.subscription {
                        LabeledContent("Credits left", value: String(localized: "\(sub.remaining.formatted()) of \(sub.limit.formatted()) characters"))
                        if sub.remaining < 500 {
                            // The usual reason a text is suddenly read by the Apple voice.
                            Label {
                                Text(verbatim: tr("Almost no characters left this month – new lines use the Apple voice until they renew.",
                                                  "Kaum noch Zeichen für diesen Monat – neue Sätze spricht die Apple-Stimme, bis sie sich erneuern."))
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill")
                            }
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        }
                    }
                    if app.voice.isLoadingVoices { ProgressView() }
                    voicePicker(title: "Main voice", id: app.voice.primaryVoiceID) { v in
                        app.voice.primaryVoiceID = v.id
                        app.voice.primaryVoiceName = v.name
                    }
                    voicePicker(title: "Second voice", id: app.voice.alternateVoiceID) { v in
                        app.voice.alternateVoiceID = v.id
                        app.voice.alternateVoiceName = v.name
                    }
                    HStack {
                        TextField("Or paste a voice ID", text: $manualVoiceID)
                            .autocorrectionDisabled()
                        Button("Use as main") {
                            app.voice.primaryVoiceID = manualVoiceID.trimmingCharacters(in: .whitespaces)
                            app.voice.primaryVoiceName = "Custom voice"
                            manualVoiceID = ""
                        }
                        .disabled(manualVoiceID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Picker("Model", selection: Binding(get: { app.voice.modelID }, set: { app.voice.modelID = $0 })) {
                        ForEach(ElevenLabsModel.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Picker("Default voice", selection: $defaultChoice) {
                        Text(app.voice.displayName(for: .primary)).tag("primary")
                        Text(app.voice.displayName(for: .alternate)).tag("alternate")
                        Text("Apple").tag("apple")
                    }
                    Button {
                        Task { await testVoice() }
                    } label: {
                        Label(testing ? "Generating…" : "Test the voice", systemImage: "play.circle")
                    }
                    .disabled(testing)
                    Button("Remove API key", role: .destructive) { confirmRemoveKey = true }
                        .confirmationDialog(Text(verbatim: tr("Remove the ElevenLabs key?", "ElevenLabs-Schlüssel entfernen?")), isPresented: $confirmRemoveKey, titleVisibility: .visible) {
                            Button(tr("Remove key", "Schlüssel entfernen"), role: .destructive) { app.voice.saveAPIKey("") }
                        } message: {
                            Text(verbatim: tr("It is deleted from your iCloud Keychain; to use ElevenLabs again you paste it once more. Lines already generated stay on this device.",
                                              "Er wird aus deinem iCloud-Schlüsselbund gelöscht; für ElevenLabs fügst du ihn danach neu ein. Bereits erzeugte Sätze bleiben auf diesem Gerät."))
                        }
                } else {
                    SecureField("ElevenLabs API key", text: $keyDraft)
                        .autocorrectionDisabled()
                    Button("Save key") {
                        app.voice.saveAPIKey(keyDraft)
                        keyDraft = ""
                        Task { await app.voice.refreshAccount() }
                    }
                    .disabled(keyDraft.trimmingCharacters(in: .whitespaces).count < 10)
                    Link(destination: URL(string: "https://elevenlabs.io/app/settings/api-keys")!) {
                        Label("Get a key at elevenlabs.io", systemImage: "arrow.up.right.square")
                    }
                }
                if let error = app.voice.lastError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            } else {
                Picker("Apple voice", selection: Binding(get: { app.voice.appleVoiceID }, set: { app.voice.appleVoiceID = $0 })) {
                    Text("Best available").tag("")
                    ForEach(VoiceService.bestAppleVoices.prefix(30), id: \.identifier) { v in
                        Text("\(v.name) (\(v.language))").tag(v.identifier)
                    }
                }
                Button { Task { await testVoice() } } label: { Label("Test the voice", systemImage: "play.circle") }
            }
            BreathVoiceControl()
            LabeledContent("Voice cache", value: cacheText)
            Button("Clear voice cache", role: .destructive) { confirmClearCache = true }
                .confirmationDialog(Text(verbatim: tr("Clear the voice cache?", "Sprachspeicher leeren?")), isPresented: $confirmClearCache, titleVisibility: .visible) {
                    Button(tr("Clear cache", "Speicher leeren"), role: .destructive) {
                        app.voice.clearCache()
                        cacheText = app.voice.cacheSizeText
                    }
                } message: {
                    Text(verbatim: tr("Every ElevenLabs line is generated again the next time it plays – that costs credits again and needs a connection.",
                                      "Jeder ElevenLabs-Satz wird beim nächsten Abspielen neu erzeugt – das kostet erneut Credits und braucht eine Verbindung."))
                }
        } header: {
            Text("Voice")
        } footer: {
            Text("Your key is stored in the iCloud Keychain – never in the app’s data or on GitHub. Generated audio is cached on each device so every line costs credits only once per device.")
        }
    }

    @ViewBuilder
    private func voicePicker(title: LocalizedStringKey, id: String, onPick: @escaping (ElevenLabsVoice) -> Void) -> some View {
        Menu {
            ForEach(app.voice.voices) { v in
                Button {
                    onPick(v)
                } label: {
                    if v.id == id { Label("\(v.name) · \(v.gender) \(v.accent)", systemImage: "checkmark") }
                    else { Text("\(v.name) · \(v.gender) \(v.accent)") }
                }
            }
        } label: {
            LabeledContent(title, value: app.voice.voices.first { $0.id == id }?.name ?? (id.isEmpty ? String(localized: "Choose…") : String(localized: "Custom")))
        }
    }

    private func testVoice() async {
        testing = true
        defer { testing = false }
        let item = SpeechItem(id: "test", text: String(localized: "Hi, I'm your Maria voice. [pause 1s] Let the shoulders drop… and breathe out slowly."), style: .calm)
        let voiceID = app.voice.voiceID(for: VoiceChoice(rawValue: defaultChoice) ?? .primary)
        _ = await app.voice.prepare([item], voiceID: voiceID) { _ in }
        app.voice.speak(item, voiceID: voiceID, volume: Float(voiceVolume)) {}
        cacheText = app.voice.cacheSizeText
    }

    // MARK: Sound & session

    private var soundSection: some View {
        Section("Sound") {
            slider("Ambience", value: $ambientVolume, symbol: "cloud.rain")
            slider("Voice", value: $voiceVolume, symbol: "waveform")
            slider("Bells", value: $bellVolume, symbol: "bell")
            Toggle("Soft chimes on each breath phase", isOn: $breathChimes)
            #if os(iOS)
            Toggle("Mix with music from other apps", isOn: $mixWithOthers)
            #endif
        }
    }

    private func slider(_ title: LocalizedStringKey, value: Binding<Double>, symbol: String) -> some View {
        HStack {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .foregroundStyle(.tint)
                    .frame(width: 24)
                Text(title).lineLimit(1)
            }
            .frame(width: 130, alignment: .leading)
            .accessibilityElement(children: .combine)
            Slider(value: value, in: 0...1)
        }
    }

    private var sessionSection: some View {
        Section("Sessions") {
            Toggle("Mood check-in before & after", isOn: $moodCheckIn)
            Toggle("Captions of what is spoken", isOn: $captions)
            Toggle("Dim the screen after 25 s (eyes-closed mode)", isOn: $autoDim)
            Toggle("Haptics", isOn: $haptics)
            Picker("Countdown before start", selection: $countdown) {
                Text("None").tag(0)
                Text("3 s").tag(3)
                Text("5 s").tag(5)
                Text("10 s").tag(10)
            }
        }
    }

    private var focusSection: some View {
        Section {
            Stepper(value: $workMinutes, in: 10...120, step: 5) { Text("Work block: \(workMinutes) min") }
            Stepper(value: $focusBlocks, in: 1...6) {
                Text(verbatim: focusBlocks == 1
                     ? tr("Long break after every block", "Lange Pause nach jedem Block")
                     : tr("Long break after every \(focusBlocks) blocks", "Lange Pause nach jedem \(focusBlocks). Block"))
            }
            Picker("Short break", selection: $shortID) {
                ForEach(practices.filter { $0.kind == .breakProtocol || $0.kind == .movement || $0.kind == .anchor || $0.kind == .breathing }) { Text($0.title).tag($0.externalID) }
            }
            Picker("Long break", selection: $longID) {
                ForEach(practices.filter { $0.kind == .breakProtocol || $0.kind == .movement || $0.kind == .anchor || $0.kind == .breathing }) { Text($0.title).tag($0.externalID) }
            }
        } header: {
            Text("Focus cycle")
        } footer: {
            Text("From the Ultra-Rest protocol: short break after 50 min of work, long break after 100 min.")
        }
    }

    private var remindersSection: some View {
        Section {
            ForEach(reminders) { reminder in
                ReminderRow(reminder: reminder, practices: practices)
            }
            .onDelete { offsets in
                for i in offsets { context.delete(reminders[i]) }
                try? context.save()
            }
            Button {
                let r = Reminder(spec: ReminderSpec(practiceID: "morning-arrival", title: "", weekdays: [], hour: 7, minute: 30))
                context.insert(r)
                try? context.save()
            } label: { Label("Add reminder", systemImage: "plus") }
            #if os(iOS)
            if notificationsDenied && !reminders.isEmpty {
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: {
                    Label { Text(verbatim: tr("Turn on notifications for Maria", "Mitteilungen für Maria einschalten")) } icon: { Image(systemName: "bell.badge") }
                }
            }
            #endif
        } header: {
            Text("Reminders")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if notificationsDenied && !reminders.isEmpty {
                    Text(verbatim: tr("Notifications are turned off for Maria in the system settings – your reminders can’t appear.",
                                      "Mitteilungen sind für Maria in den Systemeinstellungen aus – deine Erinnerungen können nicht erscheinen."))
                        .foregroundStyle(.orange)
                }
                Text("Reminders sync to all your devices; each device schedules its own notifications.")
            }
        }
    }

    // MARK: iCloud sync

    private var sync: SyncMonitor { SyncMonitor.shared }

    private var accountText: String {
        switch sync.account {
        case .unknown: return String(localized: "Checking…")
        case .available: return String(localized: "Signed in")
        case .unavailable(let reason): return reason
        }
    }

    private var syncSection: some View {
        Section {
            LabeledContent("Store", value: MariaStore.isSyncing ? "iCloud" : String(localized: "This device only"))
            LabeledContent("iCloud account", value: accountText)
            LabeledContent("Connected", value: sync.line(sync.setup))
            LabeledContent("Last upload", value: sync.line(sync.lastExport))
            LabeledContent("Last download", value: sync.line(sync.lastImport))
            if let problem = sync.currentProblem {
                Text(problem).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
            if !MariaStore.isSyncing {
                Text(MariaStore.syncDescription).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("iCloud sync")
        } footer: {
            Text("Changes reach your other devices within about a minute while Maria is open there. ✓ = worked, ✗ = the latest attempt failed (reason in orange; most problems fix themselves on the next attempt).")
        }
        .task { await sync.refreshAccount() }
    }

    // MARK: Data

    private var dataSection: some View {
        Section {
            Button { app.sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.sheet = .aiPrompt(nil) } } label: {
                Label("Import from AI / CSV", systemImage: "square.and.arrow.down")
            }
            ShareLink(item: LazyCSV(name: "maria-library") { [context] in LibraryService.exportAll(in: context, includeJournal: false) }, preview: SharePreview("Maria library")) {
                Label("Export library as CSV", systemImage: "square.and.arrow.up")
            }
            ShareLink(item: LazyCSV(name: "maria-everything") { [context] in LibraryService.exportAll(in: context, includeJournal: true) }, preview: SharePreview("Maria – everything")) {
                Label("Export everything (incl. journal)", systemImage: "archivebox")
            }
            Button { showRestoreConfirm = true } label: { Label("Restore built-in practices", systemImage: "arrow.counterclockwise") }
        } header: {
            Text("Data")
        } footer: {
            Text("Everything syncs privately through your iCloud. Exports use the same CSV format the AI writes.")
        }
    }

    private func restoreBuiltIns() {
        for p in LibraryService.allPractices(in: context) where p.source == .builtIn {
            p.isArchived = false
        }
        LibraryService.seedIfNeeded(context, force: true)
        app.show(String(localized: "Built-ins restored"))
    }
}

private struct ReminderRow: View {
    @Bindable var reminder: Reminder
    let practices: [Practice]

    private static let presetDays = ["", "2,3,4,5,6", "1,7"]

    private var practiceIsMissing: Bool {
        !reminder.practiceExternalID.isEmpty && !practices.contains { $0.externalID == reminder.practiceExternalID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $reminder.isEnabled) {
                Text(practices.first { $0.externalID == reminder.practiceExternalID }?.title
                     ?? (practiceIsMissing ? tr("Practice not found", "Übung nicht gefunden") : String(localized: "Any practice")))
                    .font(.body.weight(.medium))
            }
            HStack {
                DatePicker("Time", selection: Binding(
                    get: { Calendar.current.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: Date()) ?? Date() },
                    set: {
                        let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                        reminder.hour = c.hour ?? 8
                        reminder.minute = c.minute ?? 0
                    }
                ), displayedComponents: .hourAndMinute)
                .labelsHidden()
                Spacer(minLength: 8)
                Picker("Days", selection: Binding(get: { reminder.weekdaysRaw }, set: { reminder.weekdaysRaw = $0 })) {
                    Text("Every day").tag("")
                    Text("Weekdays").tag("2,3,4,5,6")
                    Text("Weekends").tag("1,7")
                    // Days from an import (e.g. Mon, Wed, Fri) stay as they are instead of showing nothing.
                    if !Self.presetDays.contains(reminder.weekdaysRaw) {
                        Text(verbatim: reminder.weekdayText).tag(reminder.weekdaysRaw)
                    }
                }
                .labelsHidden()
            }
            // On its own row: long practice titles don't squeeze the time on small iPhones.
            Picker("Practice", selection: $reminder.practiceExternalID) {
                Text("Any practice").tag("")
                if practiceIsMissing {
                    Text(verbatim: tr("Practice not found", "Übung nicht gefunden")).tag(reminder.practiceExternalID)
                }
                ForEach(practices) { Text($0.title).tag($0.externalID) }
            }
        }
    }
}
