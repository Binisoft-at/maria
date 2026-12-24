import SwiftUI
import UniformTypeIdentifiers
import MariaCore
import BinisoftKit

/// "Your base": what another AI (or you yourself) knows about your mental health, pasted or loaded from a file, with
/// a question to ask that other AI; whether Maria may read it; your goals; the notes Maria keeps from the chat; and
/// how she talks with you. Everything stays on this device.
struct MindProfileView: View {
    @Environment(AppModel.self) private var app
    @State private var baseDraft = ""
    @State private var didLoad = false
    @State private var saveTask: Task<Void, Never>?
    @State private var isPicking = false
    @State private var fileError: String?
    @State private var newGoalTitle = ""
    @State private var newGoalWhy = ""

    /// What to ask the other AI for (copied with one tap).
    static var otherAIQuestion: String {
        tr("Summarise in bullet points what you know about my mental health, my patterns, what helps me and my goals.",
           "Fasse in Stichpunkten zusammen, was du über meine mentale Gesundheit, meine Muster, was mir hilft und meine Ziele weißt.")
    }

    var body: some View {
        let profile = MindStore.shared.profile
        Form {
            baseSection(profile)
            questionSection
            goalsSection(profile)
            memorySection(profile)
            styleSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(Text(verbatim: tr("Your base", "Deine Basis")))
        .inlineNavigationTitle()
        .onAppear {
            guard !didLoad else { return }
            MindStore.shared.load()
            baseDraft = MindStore.shared.profile.baseText
            didLoad = true
        }
        .onChange(of: baseDraft) { _, text in scheduleSave(text) }
        .onDisappear {
            saveTask?.cancel()
            saveBase(baseDraft)
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.plainText, .text, .utf8PlainText],
                      allowsMultipleSelection: false) { result in
            load(result)
        }
    }

    // MARK: Base

    private func baseSection(_ profile: MindProfile) -> some View {
        Section {
            TextEditor(text: $baseDraft)
                .frame(minHeight: 200)
                .font(.body)
                .accessibilityLabel(Text(verbatim: tr("Your base", "Deine Basis")))
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    let pasted = strings.joined(separator: "\n\n")
                    Task { @MainActor in
                        baseDraft = baseDraft.trimmed.isEmpty ? pasted : baseDraft + "\n\n" + pasted
                    }
                }
                Spacer()
                Button { isPicking = true } label: {
                    Label { Text(verbatim: tr("From a file", "Aus Datei")) } icon: { Image(systemName: "doc.text") }
                }
                .buttonStyle(.borderless)
            }
            if let fileError {
                Label { Text(verbatim: fileError) } icon: { Image(systemName: "exclamationmark.triangle") }
                    .font(.caption)
                    .foregroundStyle(Tone.errorText)
            }
            Toggle(isOn: Binding(get: { MindStore.shared.profile.shareBase },
                                 set: { value in MindStore.shared.updateProfile { $0.shareBase = value } })) {
                Text(verbatim: tr("Maria may read the base", "Maria darf die Basis lesen"))
            }
            .tint(Tone.actionFill)
            if let updated = profile.baseUpdatedAt, !profile.baseText.trimmed.isEmpty {
                Text(verbatim: tr("Last changed \(MindUI.dayTitle(updated))", "Zuletzt geändert am \(MindUI.dayTitle(updated))"))
                    .font(.caption)
                    .foregroundStyle(Tone.textSecondary)
            }
        } header: {
            Text(verbatim: tr("Your base", "Deine Basis"))
        } footer: {
            Text(verbatim: tr("What another AI or you yourself know about your mental health: patterns, what helps, goals. It stays on this device. Maria reads it in the chat only when you allow it.",
                              "Was eine andere KI oder du selbst über deine mentale Gesundheit weißt: Muster, was dir hilft, Ziele. Es bleibt auf diesem Gerät. Maria liest es im Chat nur, wenn du es erlaubst."))
        }
    }

    private var questionSection: some View {
        Section {
            Text(verbatim: Self.otherAIQuestion)
                .font(.callout)
                .foregroundStyle(Tone.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                MindUI.copy(Self.otherAIQuestion)
                Haptics.play(.success)
                app.show(tr("Question copied", "Frage kopiert"))
            } label: {
                Label { Text(verbatim: tr("Copy question", "Frage kopieren")) } icon: { Image(systemName: "doc.on.doc") }
            }
        } header: {
            Text(verbatim: tr("Ask your other AI", "Frag deine andere KI"))
        } footer: {
            Text(verbatim: tr("Paste the question into the AI you used so far, then paste its answer into the field above.",
                              "Füg die Frage in die KI ein, die du bisher genutzt hast, und füg ihre Antwort oben ins Feld ein."))
        }
    }

    // MARK: Goals

    private func goalsSection(_ profile: MindProfile) -> some View {
        // Open goals first (oldest on top), then the done ones (latest first).
        let open: [MindGoal] = profile.openGoals.sorted { $0.createdAt < $1.createdAt }
        let done: [MindGoal] = profile.goals.filter(\.isDone).sorted { ($0.doneAt ?? $0.createdAt) > ($1.doneAt ?? $1.createdAt) }
        let goals = open + done
        return Section {
            ForEach(goals) { goal in
                goalRow(goal)
            }
            TextField(tr("New goal", "Neues Ziel"), text: $newGoalTitle)
                .onSubmit(addGoal)
            TextField(tr("Why it matters to you (optional)", "Warum es dir wichtig ist (freiwillig)"), text: $newGoalWhy, axis: .vertical)
                .lineLimit(1...4)
            Button(action: addGoal) {
                Label { Text(verbatim: tr("Add goal", "Ziel hinzufügen")) } icon: { Image(systemName: "plus") }
            }
            .disabled(newGoalTitle.trimmed.isEmpty)
        } header: {
            Text(verbatim: tr("Your goals", "Deine Ziele"))
        } footer: {
            Text(verbatim: tr("Maria keeps them in mind and asks about the next step.", "Maria behält sie im Blick und fragt nach dem nächsten Schritt."))
        }
    }

    private func goalRow(_ goal: MindGoal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.s) {
            Button { MindStore.shared.setGoalDone(goal.id, done: !goal.isDone) } label: {
                Image(systemName: goal.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(goal.isDone ? Tone.successText : Tone.textSecondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(verbatim: goal.isDone ? tr("Done: \(goal.title)", "Erledigt: \(goal.title)")
                                                           : tr("Open: \(goal.title)", "Offen: \(goal.title)")))
            .accessibilityHint(Text(verbatim: goal.isDone ? tr("Marks it as open again", "Markiert es wieder als offen")
                                                          : tr("Marks it as done", "Markiert es als erledigt")))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: goal.title)
                    .strikethrough(goal.isDone)
                    .foregroundStyle(goal.isDone ? Tone.textSecondary : Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !goal.why.trimmed.isEmpty {
                    Text(verbatim: goal.why)
                        .font(.footnote)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            #if os(macOS)
            deleteButton { MindStore.shared.deleteGoal(goal.id) }
            #endif
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { MindStore.shared.deleteGoal(goal.id) } label: {
                Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
            }
            .tint(.red)
        }
    }

    private func addGoal() {
        let title = newGoalTitle.trimmed
        guard !title.isEmpty else { return }
        MindStore.shared.addGoal(title: title, why: newGoalWhy.trimmed)
        newGoalTitle = ""
        newGoalWhy = ""
        Haptics.play(.success)
    }

    // MARK: Memory

    private func memorySection(_ profile: MindProfile) -> some View {
        Section {
            if profile.memory.isEmpty {
                Text(verbatim: tr("Nothing yet. When Maria suggests remembering something in the chat, you decide.",
                                  "Noch nichts. Wenn Maria im Chat vorschlägt, sich etwas zu merken, entscheidest du."))
                    .font(.callout)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(profile.memory) { note in
                HStack(alignment: .firstTextBaseline, spacing: Gap.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: note.text)
                            .foregroundStyle(Tone.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: MindUI.dayTitle(note.createdAt))
                            .font(.caption)
                            .foregroundStyle(Tone.textSecondary)
                    }
                    Spacer(minLength: 0)
                    #if os(macOS)
                    deleteButton { MindStore.shared.deleteMemory(note.id) }
                    #endif
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button { MindStore.shared.deleteMemory(note.id) } label: {
                        Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
                    }
                    .tint(.red)
                }
            }
        } header: {
            Text(verbatim: tr("What Maria remembers", "Was Maria sich merkt"))
        } footer: {
            Text(verbatim: tr("Notes you confirmed in the chat. Maria reads them in later chats. Swipe to delete one.",
                              "Notizen, die du im Chat bestätigt hast. Maria liest sie in späteren Chats. Zum Löschen wischen."))
        }
    }

    // MARK: Style

    private var styleSection: some View {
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
    }

    // MARK: Helpers

    #if os(macOS)
    private func deleteButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "trash")
                .foregroundStyle(Tone.textSecondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: tr("Delete", "Löschen")))
    }
    #endif

    private func scheduleSave(_ text: String) {
        guard didLoad else { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            saveBase(text)
        }
    }

    private func saveBase(_ text: String) {
        guard didLoad, text != MindStore.shared.profile.baseText else { return }
        MindStore.shared.updateProfile { profile in
            profile.baseText = text
            profile.baseUpdatedAt = Date()
        }
    }

    private func load(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            fileError = tr("Couldn’t read the file.", "Die Datei konnte nicht gelesen werden.")
            return
        }
        let loaded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        guard !loaded.trimmed.isEmpty else {
            fileError = tr("The file has no text.", "Die Datei enthält keinen Text.")
            return
        }
        fileError = nil
        baseDraft = baseDraft.trimmed.isEmpty ? loaded : baseDraft + "\n\n" + loaded
    }
}
