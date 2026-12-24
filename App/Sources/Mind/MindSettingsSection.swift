import SwiftUI
import UniformTypeIdentifiers
import MariaCore

/// Settings → Mind & journal: the coach's style, shortcuts to the base and the journal, the export of all Mind data
/// as one JSON file, deleting everything, and where the data lives. Sections for the Settings form.
struct MindSettingsSection: View {
    @Environment(AppModel.self) private var app
    @State private var confirmDelete = false
    @State private var didDelete = false

    var body: some View {
        Section {
            Picker(selection: Binding(get: { MindStore.shared.profile.style },
                                      set: { style in MindStore.shared.updateProfile { $0.style = style } })) {
                ForEach(MindCoachStyle.allCases) { style in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: style.title)
                        Text(verbatim: style.detail)
                            .font(.caption)
                            .foregroundStyle(Tone.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .tag(style)
                }
            } label: {
                Text(verbatim: tr("How Maria talks with you", "Wie Maria mit dir spricht"))
            }
            .pickerStyle(.inline)
        } header: {
            Text(verbatim: tr("Coach style", "Coach-Stil"))
        }
        Section {
            Button { app.openMind(.profile) } label: {
                Label { Text(verbatim: tr("Base, goals and notes", "Basis, Ziele und Notizen")) } icon: { Image(systemName: "person.text.rectangle") }
            }
            Button { app.openMind(.journal) } label: {
                Label { Text(verbatim: tr("Open the journal", "Tagebuch öffnen")) } icon: { Image(systemName: "book") }
            }
        } header: {
            Text(verbatim: "Mind & Soul")
        }
        Section {
            ShareLink(item: MindExportFile { MindStore.shared.exportData() },
                      preview: SharePreview(tr("Maria Mind data", "Maria Mind-Daten"))) {
                Label { Text(verbatim: tr("Export Mind data (JSON)", "Mind-Daten exportieren (JSON)")) } icon: { Image(systemName: "square.and.arrow.up") }
            }
            Button(role: .destructive) { confirmDelete = true } label: {
                Label { Text(verbatim: tr("Delete all Mind data", "Alle Mind-Daten löschen")) } icon: { Image(systemName: "trash") }
            }
            if didDelete {
                CompletionNote(title: tr("Mind data deleted", "Mind-Daten gelöscht"))
            }
        } header: {
            Text(verbatim: tr("Your data", "Deine Daten"))
        } footer: {
            Text(verbatim: Self.privacyText)
        }
        .confirmationDialog(Text(verbatim: tr("Delete all Mind data?", "Alle Mind-Daten löschen?")),
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(role: .destructive) { deleteAll() } label: {
                Text(verbatim: tr("Delete everything", "Alles löschen"))
            }
            Button(role: .cancel) {} label: {
                Text(verbatim: tr("Cancel", "Abbrechen"))
            }
        } message: {
            Text(verbatim: tr("Journal, base, goals, notes, weekly checks, the chat and the scores on this device are removed. Your sessions and check-ins stay. This can’t be undone.",
                              "Tagebuch, Basis, Ziele, Notizen, Wochen-Checks, der Chat und die Werte auf diesem Gerät werden gelöscht. Deine Sitzungen und Check-ins bleiben. Das lässt sich nicht rückgängig machen."))
        }
    }

    static var privacyText: String {
        tr("Journal, base, weekly checks and the chat stay on this device; they are not synced through iCloud. Only the daily Mind and Soul numbers are shared between your devices, so each one shows the same – and they are the only thing Hera gets, when sharing with Thalia and Hera is on. Maria as a coach (Anthropic) only gets what you allow, once you set up the coach.",
           "Tagebuch, Basis, Wochen-Checks und Chat bleiben auf diesem Gerät und werden nicht über iCloud abgeglichen. Nur die täglichen Werte Mind und Soul gleichen sich zwischen deinen Geräten ab, damit jedes dasselbe zeigt – und nur sie bekommt Hera, wenn das Teilen mit Thalia und Hera eingeschaltet ist. Maria als Coach (Anthropic) bekommt nur, was du freigibst, und erst, wenn du den Coach einrichtest.")
    }

    private func deleteAll() {
        MindStore.shared.deleteAllMindData()
        Haptics.play(.success)
        withAnimation(Pace.ui) { didDelete = true }
    }
}

/// All Mind data as one JSON file for the share sheet, built only when it is shared.
struct MindExportFile: Transferable {
    let build: @MainActor @Sendable () -> Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let data = await item.build()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("maria-mind-\(MindDays.day(Date())).json")
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
