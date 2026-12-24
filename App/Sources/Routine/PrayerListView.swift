import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import MariaCore
import BinisoftKit

// Your prayer list: prayers you paste or import as text (never shipped with the app), each one startable on its own
// on iPhone, Mac and watch, with its own streak. The morning routine's prayer step can use one of them.

// MARK: - List

struct PrayerListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var showImport = false
    @State private var openPrayer: String?
    @State private var pendingDelete: Routine?

    var body: some View {
        let prayers = RoutineStore.shared.prayers
        let done = JournalStats.shared.digest.doneToday
        Form {
            if prayers.isEmpty {
                Section {
                    // You opened your prayers on purpose: Maria explains the list, nothing is proposed.
                    BuddyEmptyState(title: tr("Your prayers", "Deine Gebete"),
                                    message: tr("Paste your prayers as text – Maria splits them into parts with positions, reads them aloud and lets you mark what you know by heart.",
                                                "Füg deine Gebete als Text ein – Maria teilt sie in Teile mit Positionen, liest sie vor und du markierst, was du auswendig kannst."),
                                    pose: .explaining) {
                        Button { showImport = true } label: {
                            Text(verbatim: tr("Import prayers", "Gebete importieren"))
                        }
                        .buttonStyle(.primaryAction)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            } else {
                Section {
                    ForEach(prayers) { prayer in
                        row(prayer, doneToday: done.contains(prayer.logID))
                            .contextMenu {
                                Button {
                                    app.startRoutine(context: context, id: prayer.id)
                                } label: {
                                    Label { Text(verbatim: tr("Start", "Starten")) } icon: { Image(systemName: "play.fill") }
                                }
                                .disabled(prayer.prayerStep?.prayer.parts.isEmpty ?? true)
                                Button {
                                    if let copy = RoutineStore.shared.duplicatePrayer(prayer.id) { openPrayer = copy.id }
                                } label: {
                                    Label { Text(verbatim: tr("Duplicate", "Duplizieren")) } icon: { Image(systemName: "plus.square.on.square") }
                                }
                                Button(role: .destructive) { pendingDelete = prayer } label: {
                                    Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
                                }
                            }
                    }
                    .onMove { from, to in
                        var list = RoutineStore.shared.prayers
                        list.move(fromOffsets: from, toOffset: to)
                        RoutineStore.shared.savePrayers(list)
                    }
                    .onDelete { offsets in
                        pendingDelete = offsets.first.map { prayers[$0] }
                    }
                } footer: {
                    Text(verbatim: tr("Each prayer has its own streak. Synced with your Mac and sent to your watch.",
                                      "Jedes Gebet hat seine eigene Serie. Mit dem Mac synchronisiert und an die Watch geschickt."))
                }
            }
            Section {
                // While the list is empty, the welcome above already offers the import.
                if !prayers.isEmpty {
                    Button { showImport = true } label: {
                        Label { Text(verbatim: tr("Import prayers", "Gebete importieren")) } icon: { Image(systemName: "square.and.arrow.down") }
                    }
                }
                Button {
                    let prayer = RoutineStore.shared.addPrayer(title: tr("New prayer", "Neues Gebet"))
                    openPrayer = prayer.id
                } label: {
                    Label { Text(verbatim: tr("New prayer", "Neues Gebet")) } icon: { Image(systemName: "plus") }
                }
            } footer: {
                Text(verbatim: tr("Your texts stay in your iCloud – they are never part of the app.",
                                  "Deine Texte bleiben in deiner iCloud – sie sind nie Teil der App."))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(Text(verbatim: tr("Prayers", "Gebete")))
        .inlineNavigationTitle()
        .navigationDestination(item: $openPrayer) { id in
            PrayerEditorView(id: id)
        }
        .sheet(isPresented: $showImport) {
            PrayerImportSheet()
        }
        .confirmationDialog(Text(verbatim: tr("Delete “\(pendingDelete?.displayTitle ?? "")”?", "„\(pendingDelete?.displayTitle ?? "")“ löschen?")),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button(role: .destructive) {
                if let pendingDelete { RoutineStore.shared.deletePrayer(pendingDelete.id) }
                pendingDelete = nil
            } label: { Text(verbatim: tr("Delete", "Löschen")) }
            Button(role: .cancel) { pendingDelete = nil } label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
        } message: {
            Text(verbatim: tr("Your history stays.", "Dein Verlauf bleibt."))
        }
    }

    private func row(_ prayer: Routine, doneToday: Bool) -> some View {
        let playable = !(prayer.prayerStep?.prayer.parts.isEmpty ?? true)
        return HStack(spacing: 12) {
            Button { openPrayer = prayer.id } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(verbatim: prayer.displayTitle)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Tone.textPrimary)
                        if doneToday {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Tone.accentText)
                                .accessibilityLabel(Text(verbatim: tr("Done today", "Heute erledigt")))
                        }
                    }
                    if let step = prayer.prayerStep {
                        if !step.note.isEmpty {
                            Text(verbatim: step.note)
                                .font(.caption)
                                .foregroundStyle(Tone.textSecondary)
                                .lineLimit(2)
                        }
                        Text(verbatim: Self.summary(step))
                            .font(.caption)
                            .foregroundStyle(Tone.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            Button {
                app.startRoutine(context: context, id: prayer.id)
            } label: {
                RitualPlayCircle(playable: playable)
            }
            .buttonStyle(.plain)
            .disabled(!playable)
            .accessibilityLabel(Text(verbatim: tr("Start \(prayer.displayTitle)", "\(prayer.displayTitle) starten")))
        }
    }

    /// "14 parts · ≈ 6 min · 3 by heart"
    static func summary(_ step: RoutineStep) -> String {
        let parts = step.prayer.parts
        guard !parts.isEmpty else { return tr("No text yet", "Noch kein Text") }
        var pieces = [parts.count == 1 ? tr("1 part", "1 Teil") : tr("\(parts.count) parts", "\(parts.count) Teile"),
                      "≈ " + TimeCode.minutes(step.prayer.totalSeconds)]
        let learned = parts.filter { !$0.spoken }.count
        if learned > 0 { pieces.append(tr("\(learned) by heart", "\(learned) auswendig")) }
        pieces.append(step.prayer.mode.title)
        return pieces.joined(separator: " · ")
    }
}

/// The play button of a prayer or incantation row: the action colour, or a quiet circle while there is nothing to
/// play (the button is disabled then, so VoiceOver says so too). 34 pt to see, 44 pt to tap.
struct RitualPlayCircle: View {
    let playable: Bool

    var body: some View {
        Image(systemName: "play.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(playable ? Tone.actionForeground : Tone.textSecondary)
            .frame(width: 34, height: 34)
            .background(Circle().fill(playable ? Tone.actionFill : Tone.subtleSurface))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// The prayer list in its own sheet (older links; the list itself lives on the Rituals tab).
struct PrayerListSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PrayerListView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { dismiss() } label: { Text(verbatim: tr("Done", "Fertig")) }
                    }
                }
        }
        // Full height: prayers are edited inside, and a half sheet left them cramped.
        .presentationDetents([.large])
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 600, idealHeight: 720)
        #endif
    }
}

// MARK: - One prayer

/// A prayer of your list: name, note, mode and parts – the same form as a routine step.
struct PrayerEditorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var draft: RoutineDraft

    init(id: String) {
        _draft = State(initialValue: RoutineDraft(id: id))
    }

    var body: some View {
        Group {
            if let step = draft.routine.prayerStep {
                RoutineStepEditor(draft: draft, stepID: step.id)
            } else {
                ContentUnavailableView {
                    Label { Text(verbatim: tr("Prayer deleted", "Gebet gelöscht")) } icon: { Image(systemName: "trash") }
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
                .disabled(draft.routine.prayerStep?.prayer.parts.isEmpty ?? true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in
            draft.adoptStore()
        }
        .onDisappear { draft.saveNow() }
    }
}

// MARK: - Import

/// Several prayers at once: "== Name ==" starts a prayer. Prayers with a name you already have are updated –
/// what you know by heart stays known.
struct PrayerImportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var morningIndex: Int

    init() {
        // The morning routine takes the first prayer – unless its prayer step already has a text (one of your list
        // or its own, which linking would replace).
        let step = RoutineStore.shared.morning.steps.first { $0.kind == .prayer }
        let hasText = step.map { $0.prayer.isLinked || !$0.prayer.parts.isEmpty } ?? true
        _morningIndex = State(initialValue: hasText ? -1 : 0)
    }

    private var prayers: [PrayerImport] { PrayerText.prayers(from: text) }
    private var hasMorningPrayerStep: Bool { RoutineStore.shared.morning.steps.contains { $0.kind == .prayer } }

    var body: some View {
        let found = prayers
        NavigationStack {
            Form {
                PrayerTextInput(text: $text, severalPrayers: true)
                if !found.isEmpty {
                    Section {
                        ForEach(Array(found.enumerated()), id: \.offset) { _, prayer in
                            PrayerImportRow(prayer: prayer)
                        }
                    } header: {
                        Text(verbatim: found.count == 1 ? tr("1 prayer", "1 Gebet") : tr("\(found.count) prayers", "\(found.count) Gebete"))
                    }
                    if hasMorningPrayerStep {
                        Section {
                            Picker(selection: $morningIndex) {
                                Text(verbatim: tr("Keep as it is", "So lassen")).tag(-1)
                                ForEach(Array(found.enumerated()), id: \.offset) { index, prayer in
                                    Text(verbatim: title(prayer, index)).tag(index)
                                }
                            } label: {
                                Text(verbatim: tr("Morning routine", "Morgenroutine"))
                            }
                        } footer: {
                            Text(verbatim: tr("The prayer step of your morning routine uses this prayer.",
                                              "Der Gebets-Schritt deiner Morgenroutine nutzt dieses Gebet."))
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text(verbatim: tr("Import prayers", "Gebete importieren")))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save(found) } label: { Text(verbatim: tr("Import", "Importieren")) }
                        .disabled(found.isEmpty || found.allSatisfy(\.parts.isEmpty))
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 600)
        #endif
    }

    private func title(_ prayer: PrayerImport, _ index: Int) -> String {
        prayer.title.isEmpty ? tr("Prayer \(index + 1)", "Gebet \(index + 1)") : prayer.title
    }

    private func save(_ found: [PrayerImport]) {
        let link = found.indices.contains(morningIndex) ? morningIndex : nil
        let added = RoutineStore.shared.importPrayers(found, linkMorning: link)
        app.show(added.count == 1 ? tr("1 prayer imported", "1 Gebet übernommen") : tr("\(added.count) prayers imported", "\(added.count) Gebete übernommen"))
        dismiss()
    }
}

/// A prayer found in pasted text.
struct PrayerImportRow: View {
    let prayer: PrayerImport

    var body: some View {
        let seconds = prayer.parts.reduce(0) { $0 + $1.seconds }
        let positions = Set(prayer.parts.map(\.posture).filter { !$0.isEmpty }).count
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: prayer.title.isEmpty ? tr("Prayer", "Gebet") : prayer.title)
                .font(.subheadline.weight(.semibold))
            if !prayer.note.isEmpty {
                Text(verbatim: prayer.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(verbatim: [tr("\(prayer.parts.count) parts", "\(prayer.parts.count) Teile"),
                            "≈ " + TimeCode.minutes(seconds),
                            positions > 0 ? tr("\(positions) positions", "\(positions) Positionen") : ""]
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The text field for prayers: type, paste or load a text file.
struct PrayerTextInput: View {
    @Binding var text: String
    var severalPrayers = false
    @State private var isPicking = false
    @State private var error: String?

    var body: some View {
        Section {
            TextEditor(text: $text)
                .frame(minHeight: 220)
                .font(.body)
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    let pasted = strings.joined(separator: "\n\n")
                    Task { @MainActor in
                        text = text.isEmpty ? pasted : text + "\n\n" + pasted
                    }
                }
                Spacer()
                Button { isPicking = true } label: {
                    Label { Text(verbatim: tr("From a file", "Aus Datei")) } icon: { Image(systemName: "doc.text") }
                }
                .buttonStyle(.borderless)
            }
            if let error {
                Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle") }
                    .font(.caption)
                    .foregroundStyle(Tone.errorText)
            }
        } header: {
            Text(verbatim: severalPrayers ? tr("Your prayers", "Deine Gebete") : tr("Your prayer", "Dein Gebet"))
        } footer: {
            Text(verbatim: footer)
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.plainText, .text, .utf8PlainText], allowsMultipleSelection: false) { result in
            load(result)
        }
    }

    private var footer: String {
        let parts = tr("A blank line starts a new part. “# Title” names a part, “[Standing]” sets the position until the next one, “3×” at the start of a part says it three times.",
                       "Eine Leerzeile beginnt einen neuen Teil. „# Titel“ benennt einen Teil, „[Stehen]“ setzt die Position bis zur nächsten, „3×“ am Anfang eines Teils spricht ihn dreimal.")
        guard severalPrayers else { return parts }
        return parts + " " + tr("A line “== Name ==” starts the next prayer, “> …” right after it is its note.",
                                "Eine Zeile „== Name ==“ beginnt das nächste Gebet, „> …“ direkt danach ist sein Hinweis.")
    }

    private func load(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            error = tr("Couldn’t read the file.", "Die Datei konnte nicht gelesen werden.")
            return
        }
        let loaded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        guard !loaded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = tr("The file has no text.", "Die Datei enthält keinen Text.")
            return
        }
        error = nil
        text = loaded
    }
}

// MARK: - Today

/// Your prayers on Today: one quiet rail – done ones checked, the next one lit, a tap starts one.
struct PrayersCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    /// The day on screen (Today's clock); done-today comes from the journal digest, which starts over at midnight.
    var day: Date = .now

    var body: some View {
        let prayers = RoutineStore.shared.prayers.filter { !($0.prayerStep?.prayer.parts.isEmpty ?? true) }
        if !prayers.isEmpty {
            let done = JournalStats.shared.digest.doneToday
            let next = prayers.first { !done.contains($0.logID) }?.id
            RitualRail(title: tr("Prayers", "Gebete"), items: prayers,
                       done: prayers.filter { done.contains($0.logID) }.count,
                       onAll: { app.openRituals(.prayers) }) { prayer in
                RitualCapsule(title: RitualCapsule.shortTitle(prayer.displayTitle), seconds: prayer.estimatedSeconds,
                              done: done.contains(prayer.logID), isNext: prayer.id == next, tint: Color.accentColor,
                              isVisible: !app.isRoutinePresented) {
                    app.startRoutine(context: context, id: prayer.id)
                }
                .accessibilityHint(Text(verbatim: tr("Starts the prayer", "Startet das Gebet")))
            }
        }
    }
}
