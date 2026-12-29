import SwiftUI
import MariaCore
#if os(iOS)
import PhotosUI
import UIKit
#else
import AppKit
import UniformTypeIdentifiers
#endif

/// The list of test notes: write what you noticed (the picture of the screen you came from is already in), add
/// pictures from Photos or files, collect as many notes as you like – and send them all at once to the test inbox
/// (TestFlight builds), or export them: as text to paste into the chat, text and pictures through the share sheet,
/// or one zip file.
struct TestFeedbackView: View {
    /// Closes the list when it was opened by the floating button (a UIKit sheet); otherwise the environment's dismiss.
    var onClose: (() -> Void)?

    private var store: TestFeedbackStore { .shared }
    @Environment(\.dismiss) private var dismiss
    @FocusState private var writing: Bool
    @State private var confirmation: String?
    @State private var asksDeleteAll = false
    @State private var failure: String?
    @State private var token = ""
    @State private var isConnecting = false
    @State private var asksDisconnect = false
    #if os(iOS)
    @State private var picks: [PhotosPickerItem] = []
    #else
    @State private var importsFiles = false
    #endif

    var body: some View {
        NavigationStack {
            Form {
                composer
                collected
                sending
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle(tr("Test feedback", "Test-Feedback"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: UUID.self) { id in TestNoteEditor(id: id) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Done", "Fertig")) { close() }
                }
                ToolbarItem(placement: .primaryAction) { exportMenu }
            }
            .overlay(alignment: .bottom) { confirmationPill }
        }
        #if os(iOS)
        .onChange(of: picks) { _, items in add(items) }
        .onAppear {
            TestFeedbackBubble.suspend(true)
            store.refreshConnection()
        }
        #else
        .fileImporter(isPresented: $importsFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            add(result)
        }
        .frame(minWidth: 520, idealWidth: 600, minHeight: 560, idealHeight: 700)
        .onAppear { store.refreshConnection() }
        #endif
        .onDisappear {
            store.closeDraft()
            #if os(iOS)
            TestFeedbackBubble.suspend(false)
            #endif
        }
        .confirmationDialog(tr("Delete all notes?", "Alle Notizen löschen?"), isPresented: $asksDeleteAll, titleVisibility: .visible) {
            Button(tr("Delete \(store.notes.count) notes", "\(store.notes.count) Notizen löschen"), role: .destructive) { store.deleteAll() }
        } message: {
            Text(tr("The notes and their pictures are removed from this device.", "Die Notizen und ihre Bilder werden von diesem Gerät entfernt."))
        }
        .confirmationDialog(tr("Disconnect the test inbox?", "Test-Postfach trennen?"), isPresented: $asksDisconnect, titleVisibility: .visible) {
            Button(tr("Disconnect in all apps", "In allen Apps trennen"), role: .destructive) {
                store.disconnect()
                show(tr("Disconnected – in all Binisoft apps", "Getrennt – in allen Binisoft-Apps"))
            }
        } message: {
            Text(tr("The token is shared by all Binisoft apps: they all stop sending until it is entered again.",
                    "Den Token teilen sich alle Binisoft-Apps: alle senden erst wieder, wenn er neu eingegeben ist."))
        }
        .alert(tr("That didn't work", "Hat nicht geklappt"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    // MARK: Writing

    private var composer: some View {
        Section {
            TextField(tr("What did you notice?", "Was ist dir aufgefallen?"), text: Bindable(store).draftText, axis: .vertical)
                .lineLimit(3...10)
                .focused($writing)
            if !store.draftImages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.draftImages, id: \.self) { name in
                            FeedbackPicture(name: name, height: 132)
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        withAnimation { store.removeFromDraft(name) }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.title3)
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black.opacity(0.6))
                                    }
                                    .buttonStyle(.plain)
                                    .padding(4)
                                    .accessibilityLabel(tr("Remove picture", "Bild entfernen"))
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            HStack {
                #if os(iOS)
                PhotosPicker(selection: $picks, maxSelectionCount: 6, matching: .images) {
                    Label(tr("Pictures", "Bilder"), systemImage: "photo.on.rectangle")
                }
                #else
                Button { importsFiles = true } label: {
                    Label(tr("Pictures…", "Bilder …"), systemImage: "photo.on.rectangle")
                }
                Button { addCapture() } label: {
                    Label(tr("Window", "Fenster"), systemImage: "macwindow")
                }
                #endif
                Spacer()
                Button {
                    withAnimation { store.saveDraft() }
                    writing = false
                    show(tr("Note added", "Notiz hinzugefügt"))
                } label: {
                    Label(tr("Add", "Hinzufügen"), systemImage: "plus.circle.fill")
                        .fontWeight(.semibold)
                }
                .disabled(!store.canSaveDraft)
            }
            .buttonStyle(.borderless)
        } header: {
            Text(tr("New note", "Neue Notiz"))
        } footer: {
            if !store.draftPlace.isEmpty {
                Text(tr("From: ", "Aus: ") + store.draftPlace)
            }
        }
    }

    // MARK: The collection

    private var collected: some View {
        Section {
            if store.notes.isEmpty {
                Text(tr("Nothing collected yet. Each note keeps its pictures; export them all at once when you are done.",
                        "Noch nichts gesammelt. Jede Notiz behält ihre Bilder – wenn du fertig bist, exportierst du alle auf einmal."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.notes) { note in
                NavigationLink(value: note.id) { TestNoteRow(note: note) }
            }
            .onDelete { offsets in
                store.delete(Set(offsets.map { store.notes[$0].id }))
            }
        } header: {
            Text(tr("Collected", "Gesammelt") + (store.notes.isEmpty ? "" : " · \(store.notes.count)"))
        } footer: {
            if !store.notes.isEmpty {
                Text(tr("Notes stay on this device until you delete them. Exported ones carry a tick.",
                        "Die Notizen bleiben auf diesem Gerät, bis du sie löschst. Exportierte tragen einen Haken."))
            }
        }
    }

    // MARK: Sending

    /// One button: everything new goes to the test inbox – text and pictures, read from there in the coding chat.
    /// Not connected yet: the token, once for all Binisoft apps.
    @ViewBuilder private var sending: some View {
        if !store.isConnected {
            Section {
                SecureField(tr("GitHub token", "GitHub-Token"), text: $token)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                Button { connect() } label: {
                    HStack(spacing: 8) {
                        if isConnecting { ProgressView().controlSize(.small) }
                        Text(tr("Connect", "Verbinden"))
                    }
                    .fontWeight(.semibold)
                }
                .disabled(isConnecting || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text(tr("Test inbox", "Test-Postfach"))
            } footer: {
                Text(tr("Once for all Binisoft apps: a fine-grained token for \(TestFeedbackInbox.defaultRepository) only (Contents and Pull requests, read and write). It stays in the shared keychain.",
                        "Einmal für alle Binisoft-Apps: ein fein abgestufter Token nur für \(TestFeedbackInbox.defaultRepository) (Contents und Pull requests, Lesen und Schreiben). Er liegt im gemeinsamen Schlüsselbund."))
            }
        } else {
            Section {
                Button { send() } label: {
                    HStack(spacing: 8) {
                        if store.isSending {
                            ProgressView().controlSize(.small)
                            Text(tr("Sending…", "Wird gesendet …"))
                        } else {
                            Image(systemName: "paperplane.fill")
                            Text(tr("Send to the test inbox", "Ans Test-Postfach senden") + " · \(store.sendCount)")
                        }
                    }
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                }
                .disabled(store.isSending || (store.notes.isEmpty && !store.canSaveDraft))
            } footer: {
                Text(store.newCount == 0 && !store.canSaveDraft && !store.notes.isEmpty
                     ? tr("Everything went out already – this sends all notes again.",
                          "Alles ist schon draußen – das sendet alle Notizen noch einmal.")
                     : tr("Text and pictures go to the private test inbox on GitHub and arrive in the coding chat from there.",
                          "Text und Bilder gehen ins private Test-Postfach auf GitHub und kommen von dort in den Entwicklungs-Chat."))
            }
            Section {
                Button(role: .destructive) { asksDisconnect = true } label: {
                    Label(tr("Disconnect test inbox…", "Test-Postfach trennen …"), systemImage: "minus.circle")
                }
            }
        }
    }

    private func connect() {
        isConnecting = true
        Task {
            defer { isConnecting = false }
            do {
                try await store.connect(token: token)
                token = ""
                show(tr("Connected – for all Binisoft apps", "Verbunden – für alle Binisoft-Apps"))
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func send() {
        writing = false
        Task {
            do {
                let count = store.sendCount
                _ = try await store.send()
                show(count == 1 ? tr("Sent ✓", "Gesendet ✓") : tr("\(count) notes sent ✓", "\(count) Notizen gesendet ✓"))
            } catch is CancellationError {
                // Nothing to send, or a send is already running.
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    // MARK: Export

    private var exportMenu: some View {
        Menu {
            if store.isConnected {
                Button { send() } label: {
                    Label(tr("Send to the test inbox", "Ans Test-Postfach senden"), systemImage: "paperplane")
                }
                .disabled(store.isSending)
                Divider()
            }
            Button { copyText() } label: {
                Label(tr("Copy as text", "Als Text kopieren"), systemImage: "doc.on.doc")
            }
            #if os(iOS)
            Button { shareTextAndPictures() } label: {
                Label(tr("Share text and pictures…", "Text und Bilder teilen …"), systemImage: "square.and.arrow.up")
            }
            Button { shareArchive() } label: {
                Label(tr("Share as zip file…", "Als ZIP-Datei teilen …"), systemImage: "doc.zipper")
            }
            #else
            Button { saveArchive() } label: {
                Label(tr("Save as zip file…", "Als ZIP-Datei sichern …"), systemImage: "doc.zipper")
            }
            #endif
            Divider()
            if store.exportedCount > 0 {
                Button(role: .destructive) { store.deleteExported() } label: {
                    Label(tr("Delete exported (\(store.exportedCount))", "Exportierte löschen (\(store.exportedCount))"), systemImage: "checkmark.circle")
                }
            }
            Button(role: .destructive) { asksDeleteAll = true } label: {
                Label(tr("Delete all…", "Alle löschen …"), systemImage: "trash")
            }
            .disabled(store.notes.isEmpty)
        } label: {
            Label(tr("Export", "Exportieren"), systemImage: "square.and.arrow.up")
        }
        .disabled(store.notes.isEmpty && !store.canSaveDraft)
    }

    private func copyText() {
        let pictures = store.pictureCount
        let text = store.text()
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        store.markExported()
        show(pictures == 0
             ? tr("Copied – paste it into the chat", "Kopiert – füge es im Chat ein")
             : tr("Copied – the \(pictures) pictures come with the zip file", "Kopiert – die \(pictures) Bilder kommen mit der ZIP-Datei"))
    }

    #if os(iOS)
    private func shareTextAndPictures() {
        do {
            let files = try store.exportFiles()
            let text = store.text()
            let items: [Any] = [text] + files.pictures.map { $0 as Any }
            TestFeedbackBubble.share(items) { done in
                if done { store.markExported() }
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    private func shareArchive() {
        do {
            let zip = try store.makeArchive()
            TestFeedbackBubble.share([zip]) { done in
                if done { store.markExported() }
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    private func add(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        picks = []
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    withAnimation { store.addPicture(data) }
                }
            }
        }
    }
    #else
    private func saveArchive() {
        do {
            let zip = try store.makeArchive()
            let panel = NSSavePanel()
            panel.nameFieldStringValue = zip.lastPathComponent
            panel.allowedContentTypes = [.zip]
            guard panel.runModal() == .OK, let target = panel.url else { return }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: zip, to: target)
            store.markExported()
            NSWorkspace.shared.activateFileViewerSelecting([target])
        } catch {
            failure = error.localizedDescription
        }
    }

    private func add(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { store.addPicture(data) }
        }
    }

    /// A picture of Maria's main window as it is now.
    private func addCapture() {
        store.startDraft(with: TestFeedbackCapture.screen(), place: "")
    }
    #endif

    // MARK: Small things

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    private func show(_ text: String) {
        withAnimation { confirmation = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            withAnimation { if confirmation == text { confirmation = nil } }
        }
    }

    @ViewBuilder private var confirmationPill: some View {
        if let confirmation {
            Text(confirmation)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// One note in the list: its text, its pictures small, when and from which build.
private struct TestNoteRow: View {
    let note: TestNote

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note.text.isEmpty ? tr("(pictures only)", "(nur Bilder)") : note.text)
                .font(.body)
                .lineLimit(4)
                .foregroundStyle(note.text.isEmpty ? .secondary : .primary)
            if !note.images.isEmpty {
                HStack(spacing: 6) {
                    ForEach(note.images.prefix(5), id: \.self) { name in
                        FeedbackPicture(name: name, height: 48)
                    }
                    if note.images.count > 5 {
                        Text("+\(note.images.count - 5)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 6) {
                Text(note.createdAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                if !note.place.isEmpty { Text("· " + note.place).lineLimit(1) }
                if note.exportedAt != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel(tr("Exported", "Exportiert"))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// Changing a note: its text and which pictures stay.
private struct TestNoteEditor: View {
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var note: TestNote?

    var body: some View {
        Form {
            if let binding = Binding($note) {
                Section {
                    TextField(tr("What did you notice?", "Was ist dir aufgefallen?"), text: binding.text, axis: .vertical)
                        .lineLimit(3...14)
                } footer: {
                    Text([binding.wrappedValue.place, "Build " + binding.wrappedValue.build].filter { !$0.isEmpty && $0 != "Build " }.joined(separator: " · "))
                }
                if !binding.wrappedValue.images.isEmpty {
                    Section(tr("Pictures", "Bilder")) {
                        ForEach(binding.wrappedValue.images, id: \.self) { name in
                            FeedbackPicture(name: name, height: 260)
                                .frame(maxWidth: .infinity)
                        }
                        .onDelete { offsets in note?.images.remove(atOffsets: offsets) }
                    }
                }
                Section {
                    Button(role: .destructive) {
                        TestFeedbackStore.shared.delete([id])
                        note = nil
                        dismiss()
                    } label: {
                        Label(tr("Delete note", "Notiz löschen"), systemImage: "trash")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(tr("Note", "Notiz"))
        .onAppear { note = TestFeedbackStore.shared.note(id) }
        .onDisappear {
            if let note { TestFeedbackStore.shared.update(note) }
        }
    }
}

/// A collected picture, small, with rounded corners.
struct FeedbackPicture: View {
    let name: String
    let height: CGFloat

    var body: some View {
        Group {
            if let image = TestFeedbackStore.shared.thumbnail(name) {
                #if os(iOS)
                Image(uiImage: image).resizable().scaledToFit()
                #else
                Image(nsImage: image).resizable().scaledToFit()
                #endif
            } else {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary).aspectRatio(0.5, contentMode: .fit)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .accessibilityLabel(tr("Picture", "Bild"))
    }
}
