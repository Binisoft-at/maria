import SwiftUI
import MariaCore
import BinisoftKit

/// Settings → Maria coach: the coach's own rows inside the kit's `AISettingsSection` – the coach style, what was
/// sent, deleting the chat. The kit shows them only once a key is there; the offer to take over the key of another
/// Binisoft app is `CoachKeyImportSection`, above the kit's section.
struct CoachSettingsRows: View {
    @State private var confirmDelete = false

    private var store: MindStore { MindStore.shared }
    private var chat: CoachChatModel { CoachChatModel.shared }

    var body: some View {
        Picker(selection: Binding(get: { store.profile.style },
                                  set: { style in store.updateProfile { $0.style = style } })) {
            ForEach(MindCoachStyle.allCases) { style in
                Text(verbatim: style.title).tag(style)
            }
        } label: {
            VStack(alignment: .leading, spacing: Gap.xxs) {
                Text(verbatim: tr("Coach style", "Coach-Stil"))
                Text(verbatim: store.profile.style.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        NavigationLink {
            SentLogView()
        } label: {
            Label(tr("What Claude gets", "Was Claude bekommt"), systemImage: "doc.text.magnifyingglass")
        }

        Text(verbatim: CoachConsent.retention)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        Button(role: .destructive) {
            confirmDelete = true
        } label: {
            Label(tr("Delete chat", "Chat löschen"), systemImage: "trash")
        }
        .disabled(chat.isDemo)
        .confirmationDialog(Text(verbatim: tr("Delete the coach chat?", "Coach-Chat löschen?")), isPresented: $confirmDelete,
                            titleVisibility: .visible) {
            Button(tr("Delete chat", "Chat löschen"), role: .destructive) { chat.clearChat() }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(verbatim: tr("The chat is deleted on this device. Your goals, notes and journal stay.",
                              "Der Chat wird auf diesem Gerät gelöscht. Deine Ziele, Notizen und dein Tagebuch bleiben."))
        }
        .task {
            store.load()
            chat.load()
        }
    }
}

/// Above the kit's section while there is no key yet: the key another Binisoft app already keeps (the kit hides its
/// extra rows until a key is there). Shows nothing when there is none.
struct CoachKeyImportSection: View {
    @Environment(AppModel.self) private var app
    @State private var found = false

    var body: some View {
        Group {
            if found && !app.ai.hasKey {
                Section {
                    CoachKeyImportRow(service: app.ai)
                } footer: {
                    Text(verbatim: tr("Maria takes over the key from your other Binisoft app. It's never shown.",
                                      "Maria übernimmt den Schlüssel aus deiner anderen Binisoft-App. Er wird nie angezeigt."))
                }
            }
        }
        .task(id: app.ai.hasKey) {
            found = !app.ai.hasKey && SisterAIKey.find() != nil
        }
    }
}

/// "Use the key from your other Binisoft app" as a Form row.
struct CoachKeyImportRow: View {
    let service: AIService
    @State private var saving = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.xxs) {
            Button {
                Task { await CoachKeyImport.run(service: service, saving: $saving, problem: $problem) }
            } label: {
                HStack(spacing: Gap.xs) {
                    Label(tr("Use the key from your other Binisoft app", "Schlüssel aus deiner anderen Binisoft-App verwenden"),
                          systemImage: "key")
                    if saving {
                        Spacer()
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .disabled(saving)
            if let problem {
                Text(verbatim: problem)
                    .font(.footnote)
                    .foregroundStyle(Tone.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The same offer as a card above the kit's setup steps in the chat.
struct CoachKeyImportCard: View {
    let service: AIService
    let onDone: () -> Void
    @State private var saving = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            Label {
                Text(verbatim: tr("You already have a key", "Du hast schon einen Schlüssel"))
            } icon: {
                Image(systemName: "key.fill")
                    .accessibilityHidden(true)
            }
            .font(.headline)
            .foregroundStyle(Tone.textPrimary)
            Text(verbatim: tr("Your other Binisoft app keeps an Anthropic API key. Maria can use it too – it's never shown.",
                              "Deine andere Binisoft-App hat einen Anthropic-Schlüssel. Maria kann ihn mitbenutzen – er wird nie angezeigt."))
                .font(.callout)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task {
                    await CoachKeyImport.run(service: service, saving: $saving, problem: $problem)
                    if service.hasKey { onDone() }
                }
            } label: {
                HStack(spacing: Gap.xs) {
                    if saving { ProgressView().controlSize(.small) }
                    Text(verbatim: tr("Use the key from your other Binisoft app", "Schlüssel aus deiner anderen Binisoft-App verwenden"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .disabled(saving)
            if let problem {
                Text(verbatim: problem)
                    .font(.footnote)
                    .foregroundStyle(Tone.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
    }
}

/// Reads the other app's key at the moment of the tap and hands it to the kit, which checks and saves it as its own.
/// The key never sits in view state.
@MainActor
enum CoachKeyImport {
    static func run(service: AIService, saving: Binding<Bool>, problem: Binding<String?>) async {
        guard !saving.wrappedValue else { return }
        problem.wrappedValue = nil
        guard let key = SisterAIKey.find() else {
            problem.wrappedValue = tr("The key from your other app isn't there any more. Paste a key instead.",
                                      "Der Schlüssel aus deiner anderen App ist nicht mehr da. Füg stattdessen einen Schlüssel ein.")
            return
        }
        saving.wrappedValue = true
        defer { saving.wrappedValue = false }
        do {
            try await service.saveKey(key)
            Haptics.play(.success)
        } catch let error as AIError {
            problem.wrappedValue = CoachErrorText.message(error)
        } catch {
            problem.wrappedValue = tr("Maria couldn't take over the key. Paste it yourself instead.",
                                      "Maria konnte den Schlüssel nicht übernehmen. Füg ihn stattdessen selbst ein.")
        }
    }
}
