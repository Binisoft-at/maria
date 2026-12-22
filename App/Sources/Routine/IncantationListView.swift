import SwiftUI
import SwiftData
import AVFoundation
import UniformTypeIdentifiers
import MariaCore

// Your incantations: your own recordings (never shipped with the app), each playable on its own on iPhone, Mac and
// watch, with its own streak. The list syncs through iCloud; the recordings stay on the device that imported them
// and the iPhone sends them to the watch.

extension RoutineAudio {
    /// The length of a recording in seconds (0 if unreadable).
    static func duration(of url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        guard let time = try? await asset.load(.duration) else { return 0 }
        let seconds = CMTimeGetSeconds(time)
        return seconds.isFinite && seconds > 0 ? seconds : 0
    }

    /// "evening_incantations_wbgmusic" → "Evening incantations".
    static func title(fromFileName name: String) -> String {
        let words = name
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .filter { !["wbgmusic", "bgmusic", "music", "final", "v1", "v2"].contains($0.lowercased()) }
        let joined = words.joined(separator: " ")
        guard let first = joined.first else { return name }
        return first.uppercased() + joined.dropFirst()
    }
}

// MARK: - List

struct IncantationListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var isImporting = false
    @State private var importError: String?
    @State private var openIncantation: String?
    @State private var pendingDelete: Routine?

    var body: some View {
        let incantations = RoutineStore.shared.incantations
        let done = JournalStats.shared.digest.doneToday
        Form {
            if incantations.isEmpty {
                Section {
                    BuddyEmptyState(title: tr("Your incantations", "Deine Incantations"),
                                    message: tr("Add your recordings – each one plays on its own, here and on your watch.",
                                                "Füg deine Aufnahmen hinzu – jede spielt für sich, hier und auf deiner Watch."),
                                    pose: .explaining) {
                        Button { isImporting = true } label: {
                            Text(verbatim: tr("Add recordings", "Aufnahmen hinzufügen"))
                        }
                        .buttonStyle(.primaryAction)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            } else {
                Section {
                    ForEach(incantations) { incantation in
                        row(incantation, doneToday: done.contains(incantation.logID))
                            .contextMenu {
                                Button {
                                    app.startRoutine(context: context, id: incantation.id)
                                } label: {
                                    Label { Text(verbatim: tr("Start", "Starten")) } icon: { Image(systemName: "play.fill") }
                                }
                                .disabled(!RoutineStore.shared.isPlayable(incantation))
                                Button(role: .destructive) { pendingDelete = incantation } label: {
                                    Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
                                }
                            }
                    }
                    .onMove { from, to in
                        var list = RoutineStore.shared.incantations
                        list.move(fromOffsets: from, toOffset: to)
                        RoutineStore.shared.saveIncantations(list)
                    }
                    .onDelete { offsets in
                        pendingDelete = offsets.first.map { incantations[$0] }
                    }
                } footer: {
                    Text(verbatim: tr("Each one keeps its own history. The recordings stay on this device and go to your watch.",
                                      "Jede hat ihren eigenen Verlauf. Die Aufnahmen bleiben auf diesem Gerät und gehen an deine Watch."))
                }
            }
            Section {
                Button { isImporting = true } label: {
                    Label { Text(verbatim: tr("Add recordings", "Aufnahmen hinzufügen")) } icon: { Image(systemName: "plus") }
                }
                if let importError {
                    Label { Text(verbatim: importError) } icon: { Image(systemName: "exclamationmark.triangle") }
                        .font(.caption)
                        .foregroundStyle(Tone.errorText)
                }
            } footer: {
                Text(verbatim: tr("A recording with the name of an existing incantation replaces its recording.",
                                  "Eine Aufnahme mit dem Namen einer vorhandenen Incantation ersetzt deren Aufnahme."))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(Text(verbatim: tr("Incantations", "Incantations")))
        .inlineNavigationTitle()
        .navigationDestination(item: $openIncantation) { id in
            IncantationEditorView(id: id)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            add(result)
        }
        .confirmationDialog(Text(verbatim: tr("Delete “\(pendingDelete?.displayTitle ?? "")”?", "„\(pendingDelete?.displayTitle ?? "")“ löschen?")),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button(role: .destructive) {
                if let pendingDelete { RoutineStore.shared.deleteIncantation(pendingDelete.id) }
                pendingDelete = nil
            } label: { Text(verbatim: tr("Delete", "Löschen")) }
            Button(role: .cancel) { pendingDelete = nil } label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
        } message: {
            Text(verbatim: tr("Your journal entries stay.", "Deine Tagebuch-Einträge bleiben."))
        }
    }

    private func row(_ incantation: Routine, doneToday: Bool) -> some View {
        let playable = RoutineStore.shared.isPlayable(incantation)
        return HStack(spacing: 12) {
            Button { openIncantation = incantation.id } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(verbatim: incantation.displayTitle)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Tone.textPrimary)
                        if doneToday {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Tone.accentText)
                                .accessibilityLabel(Text(verbatim: tr("Done today", "Heute erledigt")))
                        }
                    }
                    // Not a dead end: the row opens the incantation, where the recording can be added again.
                    Text(verbatim: playable ? TimeCode.minutes(incantation.estimatedSeconds)
                                            : tr("Recording not on this device – open to add it", "Aufnahme nicht auf diesem Gerät – öffnen, um sie hinzuzufügen"))
                        .font(.caption)
                        .foregroundStyle(Tone.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            Button {
                app.startRoutine(context: context, id: incantation.id)
            } label: {
                RitualPlayCircle(playable: playable)
            }
            .buttonStyle(.plain)
            .disabled(!playable)
            .accessibilityLabel(Text(verbatim: tr("Start \(incantation.displayTitle)", "\(incantation.displayTitle) starten")))
        }
    }

    private func add(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            Task { @MainActor in
                importError = await IncantationImport.add(urls, app: app)
            }
        }
    }
}

/// Recordings from Files become incantations (the list here and the Add menu on the Rituals tab).
@MainActor
enum IncantationImport {
    /// Copies the recordings into the app and adds one incantation each. Returns the last error, if any.
    static func add(_ urls: [URL], app: AppModel) async -> String? {
        var files: [RoutineAudioFile] = []
        var failure: String?
        for url in urls {
            do {
                let name = try RoutineAudio.importFile(from: url)
                let seconds = await RoutineAudio.duration(of: RoutineAudio.url(name))
                let title = RoutineAudio.title(fromFileName: url.deletingPathExtension().lastPathComponent)
                files.append(RoutineAudioFile(id: name, title: title, seconds: seconds))
            } catch {
                failure = error.localizedDescription
            }
        }
        guard !files.isEmpty else { return failure }
        RoutineStore.shared.importIncantations(files)
        app.show(files.count == 1 ? tr("1 incantation added", "1 Incantation hinzugefügt")
                                  : tr("\(files.count) incantations added", "\(files.count) Incantations hinzugefügt"))
        return nil
    }
}

/// The incantation list in its own sheet (older links; the list itself lives on the Rituals tab).
struct IncantationListSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            IncantationListView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { dismiss() } label: { Text(verbatim: tr("Done", "Fertig")) }
                    }
                }
        }
        // Full height: the editor pushes inside, and a half sheet left it cramped.
        .presentationDetents([.large])
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 520, idealHeight: 640)
        #endif
    }
}

/// One incantation: name, recordings, affirmations, music – the same form as a routine step.
struct IncantationEditorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var draft: RoutineDraft

    init(id: String) {
        _draft = State(initialValue: RoutineDraft(id: id))
    }

    var body: some View {
        Group {
            if let step = draft.routine.audioStep, draft.routine.isIncantation {
                RoutineStepEditor(draft: draft, stepID: step.id)
            } else {
                ContentUnavailableView {
                    Label { Text(verbatim: tr("Incantation deleted", "Incantation gelöscht")) } icon: { Image(systemName: "trash") }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    draft.saveNow()
                    app.startRoutine(context: context, id: draft.routineID)
                } label: {
                    Label { Text(verbatim: tr("Start", "Starten")) } icon: { Image(systemName: "play.fill") }
                }
                .disabled(!RoutineStore.shared.isPlayable(draft.routine))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in
            draft.adoptStore()
        }
        .onDisappear { draft.saveNow() }
    }
}

// MARK: - Today

/// Your incantations on Today: the same quiet rail as the prayers – a tap plays one.
struct IncantationsCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    /// The day on screen (Today's clock); done-today comes from the journal digest, which starts over at midnight.
    var day: Date = .now

    var body: some View {
        let incantations = RoutineStore.shared.incantations.filter { RoutineStore.shared.isPlayable($0) }
        if !incantations.isEmpty {
            let done = JournalStats.shared.digest.doneToday
            RitualRail(title: tr("Incantations", "Incantations"), items: incantations,
                       done: incantations.filter { done.contains($0.logID) }.count,
                       onAll: { app.openRituals(.incantations) }) { incantation in
                RitualCapsule(title: incantation.displayTitle, seconds: incantation.estimatedSeconds,
                              done: done.contains(incantation.logID), isNext: false, tint: Color(hex: 0xC8553D),
                              isVisible: !app.isRoutinePresented) {
                    app.startRoutine(context: context, id: incantation.id)
                }
                .accessibilityHint(Text(verbatim: tr("Plays the incantation", "Spielt die Incantation ab")))
            }
        }
    }
}
