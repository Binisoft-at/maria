import SwiftUI
import MariaCore
import BinisoftKit

/// The journal's questions to choose from (a sheet): today's question first, then every theme. Choosing one closes
/// the list and opens a new entry with that question.
struct MindPromptPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            MindPromptList(offersFreeWriting: true) { promptID in
                open(promptID)
            }
            .navigationTitle(Text(verbatim: tr("Choose a question", "Frage wählen")))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
                }
            }
        }
    }

    /// One sheet after the other: this list closes, then the editor opens.
    private func open(_ promptID: String?) {
        app.sheet = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            app.sheet = .mindWrite(promptID)
        }
    }
}

/// The questions by theme, as a list. `onPick` gets a prompt id, or nil for free writing.
struct MindPromptList: View {
    var offersFreeWriting = false
    let onPick: (String?) -> Void

    var body: some View {
        let now = Date()
        let daily = MindPrompts.daily(for: MindDays.day(now), moment: DayMoment(date: now))
        let dailyQuestion = MindPrompts.question(for: daily.id)
        List {
            if dailyQuestion != nil || offersFreeWriting {
                Section {
                    if let dailyQuestion {
                        row(daily.id, question: dailyQuestion, caption: tr("Question of the day", "Frage des Tages"), symbol: daily.theme.symbol)
                    }
                    if offersFreeWriting {
                        Button { onPick(nil) } label: {
                            HStack(spacing: Gap.s) {
                                Image(systemName: "square.and.pencil")
                                    .foregroundStyle(Tone.accentText)
                                    .frame(minWidth: 24)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: tr("Free writing", "Freies Schreiben"))
                                        .foregroundStyle(Tone.textPrimary)
                                    Text(verbatim: tr("Without a question", "Ohne Frage"))
                                        .font(.caption)
                                        .foregroundStyle(Tone.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Tone.surface)
                    }
                }
            }
            ForEach(MindPromptTheme.allCases) { theme in
                let questions = Self.questions(in: theme)
                if !questions.isEmpty {
                    Section {
                        ForEach(questions) { item in
                            row(item.id, question: item.text, caption: nil, symbol: nil)
                        }
                    } header: {
                        Label { Text(verbatim: theme.title) } icon: { Image(systemName: theme.symbol) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
    }

    private struct Question: Identifiable {
        let id: String
        let text: String
    }

    /// The prompts of a theme that have a question in the app language.
    private static func questions(in theme: MindPromptTheme) -> [Question] {
        MindPrompts.prompts(in: theme).compactMap { prompt in
            MindPrompts.question(for: prompt.id).map { Question(id: prompt.id, text: $0) }
        }
    }

    private func row(_ id: String, question: String, caption: String?, symbol: String?) -> some View {
        Button { onPick(id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Gap.s) {
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(Tone.accentText)
                        .frame(minWidth: 24)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if let caption {
                        Text(verbatim: caption)
                            .eyebrowStyle()
                            .foregroundStyle(Tone.accentText)
                    }
                    Text(verbatim: question)
                        .foregroundStyle(Tone.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Tone.surface)
    }
}
