import SwiftUI
import MariaCore
import BinisoftKit

/// Writing in the journal (a sheet). An entry has one or more parts – free text, or a question and its answer – and
/// two optional ratings. "Save" keeps the entry on this device and then asks, on a second page of the same sheet,
/// what Maria may read: every part starts private, and closing that page without a choice keeps everything private
/// (undecided counts as private). After the choice comes a short confirmation – with the help lines when the words
/// point to a hard time.
///
/// A question from the coach (`pendingQuestion`) is not in the prompt catalogue. It is stored as a free-writing part
/// (`promptID == nil`) whose text starts with the question, then a blank line, then the answer: no unknown prompt id
/// is ever stored, `MindJournalBook.heading` stays "Free writing", and the preview and the coach see the question
/// together with the answer.
struct MindJournalEditor: View {
    /// A question to write about, set by the coach right before it presents `.mindWrite(nil)`. The editor takes it
    /// (and clears it) when it appears.
    @MainActor static var pendingQuestion: String?

    let promptID: String?
    let entryID: UUID?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private enum Stage {
        case write, privacy, done
    }

    private struct Draft: Identifiable, Equatable {
        let id: UUID
        var promptID: String?
        /// A question that is not in the catalogue (from the coach), saved at the start of the text.
        var customQuestion: String?
        var text: String
        var sharing: MindSharing
    }

    @State private var stage: Stage
    @State private var drafts: [Draft]
    @State private var initialTexts: [String]
    @State private var mood: Int
    @State private var meaning: Int
    private let initialMood: Int
    private let initialMeaning: Int
    private let createdAt: Date?
    /// Part id → "Maria may read this" (missing = off).
    @State private var allowed: [UUID: Bool]
    /// The entry as saved – the privacy page lists its parts.
    @State private var savedID: UUID?
    @State private var savedParts: [MindJournalPart]
    @State private var care: MindCare?
    @State private var sharedCount = 0
    @State private var showsPromptList = false
    @State private var confirmDiscard = false
    @State private var didAppear = false

    init(promptID: String?, entryID: UUID?) {
        self.promptID = promptID
        self.entryID = entryID
        var drafts: [Draft] = []
        var allowed: [UUID: Bool] = [:]
        var parts: [MindJournalPart] = []
        var mood = 0
        var meaning = 0
        var created: Date?
        if let entryID, let entry = MindStore.shared.entry(entryID) {
            drafts = entry.parts.map { Draft(id: $0.id, promptID: $0.promptID, customQuestion: nil, text: $0.text, sharing: $0.sharing) }
            parts = entry.parts.filter { !$0.text.trimmed.isEmpty }
            for part in entry.parts { allowed[part.id] = part.isShared }
            mood = entry.mood ?? 0
            meaning = entry.meaning ?? 0
            created = entry.createdAt
        }
        if drafts.isEmpty {
            // Only a prompt from the catalogue becomes a question part.
            let known = promptID.flatMap { MindPrompts.question(for: $0) != nil ? $0 : nil }
            drafts = [Draft(id: UUID(), promptID: known, customQuestion: nil, text: "", sharing: .undecided)]
        }
        var start = Stage.write
        #if DEBUG
        // Screenshot runs: straight on the privacy page of the given (demo) entry.
        if entryID != nil, !parts.isEmpty, MindDemo.openPrivacyStep { start = .privacy }
        #endif
        _stage = State(initialValue: start)
        _drafts = State(initialValue: drafts)
        _initialTexts = State(initialValue: Self.texts(drafts))
        _mood = State(initialValue: mood)
        _meaning = State(initialValue: meaning)
        initialMood = mood
        initialMeaning = meaning
        createdAt = created
        _allowed = State(initialValue: allowed)
        _savedID = State(initialValue: start == .privacy ? entryID : nil)
        _savedParts = State(initialValue: start == .privacy ? parts : [])
    }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .write: writePage
                case .privacy: privacyPage
                case .done: donePage
                }
            }
            .pageBackground()
            .navigationTitle(Text(verbatim: title))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { leadingButton }
                ToolbarItem(placement: .confirmationAction) { trailingButton }
            }
            .confirmationDialog(Text(verbatim: entryID == nil ? tr("Discard this entry?", "Diesen Eintrag verwerfen?")
                                                                : tr("Discard your changes?", "Deine Änderungen verwerfen?")),
                                isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(role: .destructive) { dismiss() } label: {
                    Text(verbatim: tr("Discard", "Verwerfen"))
                }
                Button(role: .cancel) {} label: {
                    Text(verbatim: tr("Keep writing", "Weiterschreiben"))
                }
            } message: {
                Text(verbatim: tr("What you wrote here is not saved.", "Was du hier geschrieben hast, wird nicht gespeichert."))
            }
            .sheet(isPresented: $showsPromptList) {
                NavigationStack {
                    MindPromptList(offersFreeWriting: true) { picked in
                        drafts.append(Draft(id: UUID(), promptID: picked, customQuestion: nil, text: "", sharing: .undecided))
                        showsPromptList = false
                    }
                    .navigationTitle(Text(verbatim: tr("Add a question", "Frage hinzufügen")))
                    .inlineNavigationTitle()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { showsPromptList = false } label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
                        }
                    }
                }
                #if os(macOS)
                .frame(minWidth: 480, idealWidth: 560, minHeight: 520, idealHeight: 640)
                #endif
            }
        }
        // Nothing typed is lost to an accidental swipe: with unsaved text, closing goes through "Discard?".
        .interactiveDismissDisabled(stage == .write && isDirty)
        .onAppear { takePendingQuestion() }
    }

    private var title: String {
        switch stage {
        case .write: return entryID == nil ? tr("New entry", "Neuer Eintrag") : tr("Edit entry", "Eintrag bearbeiten")
        case .privacy: return tr("Privacy", "Freigabe")
        case .done: return tr("Saved", "Gespeichert")
        }
    }

    @ViewBuilder
    private var leadingButton: some View {
        switch stage {
        case .write:
            Button {
                if isDirty { confirmDiscard = true } else { dismiss() }
            } label: {
                Text(verbatim: tr("Cancel", "Abbrechen"))
            }
        case .privacy:
            // The entry is saved already; without a choice every part stays private.
            Button { dismiss() } label: {
                Text(verbatim: tr("Later", "Später"))
            }
            .accessibilityHint(Text(verbatim: tr("Everything stays private for now", "Alles bleibt vorerst privat")))
        case .done:
            EmptyView()
        }
    }

    @ViewBuilder
    private var trailingButton: some View {
        switch stage {
        case .write:
            Button { save() } label: {
                Text(verbatim: tr("Save", "Speichern"))
            }
            .disabled(!canSave)
        case .privacy, .done:
            // The page's own buttons carry the choice and "Done".
            EmptyView()
        }
    }

    // MARK: Write

    private var writePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.xl) {
                ForEach($drafts) { $draft in
                    partEditor($draft)
                }
                Button { showsPromptList = true } label: {
                    Label { Text(verbatim: tr("Add a question", "Frage hinzufügen")) } icon: { Image(systemName: "plus") }
                }
                .buttonStyle(.secondaryAction)
                moodCard
                meaningCard
            }
            .padding(.horizontal, Gap.page)
            .padding(.top, Gap.xs)
            .padding(.bottom, Gap.xxl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func partEditor(_ draft: Binding<Draft>) -> some View {
        let value = draft.wrappedValue
        let isQuestion = value.customQuestion != nil || value.promptID != nil
        return VStack(alignment: .leading, spacing: Gap.s) {
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Text(verbatim: heading(of: value))
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Gap.xs)
                if drafts.count > 1 {
                    Menu {
                        Button(role: .destructive) { remove(value.id) } label: {
                            Label { Text(verbatim: tr("Remove this part", "Diesen Teil entfernen")) } icon: { Image(systemName: "trash") }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundStyle(Tone.textSecondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel(Text(verbatim: tr("Options for this part", "Optionen für diesen Teil")))
                }
            }
            MindTextArea(text: draft.text,
                         placeholder: isQuestion ? tr("Your answer", "Deine Antwort") : tr("What’s on your mind?", "Was beschäftigt dich?"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private var moodCard: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            optionalTitle(tr("How are you?", "Wie geht’s dir?"))
            MoodPicker(mood: $mood)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private var meaningCard: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            optionalTitle(tr("How meaningful did the day feel?", "Wie sinnvoll fühlte sich der Tag an?"))
            MindScalePicker(value: $meaning, labels: MindUI.meaningLabels)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private func optionalTitle(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: text)
                .font(.headline)
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: tr("Optional", "Freiwillig"))
                .font(.caption)
                .foregroundStyle(Tone.textSecondary)
        }
    }

    // MARK: Privacy

    private var privacyPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.xl) {
                VStack(alignment: .leading, spacing: Gap.xs) {
                    Text(verbatim: tr("What may Maria read?", "Was darf Maria lesen?"))
                        .font(.title.weight(.bold))
                        .foregroundStyle(Tone.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: tr("Maria only reads what you allow here. Private stays on this device only.",
                                      "Maria liest nur, was du hier freigibst. Privat bleibt nur auf diesem Gerät."))
                        .font(.body)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if app.ai.readiness != .ready {
                        Label {
                            Text(verbatim: tr("Applies once you set up the coach.", "Gilt, sobald du den Coach einrichtest."))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                        .font(.footnote)
                        .foregroundStyle(Tone.textSecondary)
                    }
                }
                VStack(spacing: Gap.s) {
                    ForEach(savedParts) { part in
                        privacyRow(part)
                    }
                }
            }
            .padding(.horizontal, Gap.page)
            .padding(.top, Gap.xs)
            .padding(.bottom, Gap.xl)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) { privacyButtons }
    }

    private func privacyRow(_ part: MindJournalPart) -> some View {
        let heading = MindUI.heading(of: part)
        let isOn = Binding(get: { allowed[part.id] ?? false }, set: { allowed[part.id] = $0 })
        return VStack(alignment: .leading, spacing: Gap.s) {
            Text(verbatim: heading)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Tone.accentText)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: part.text.trimmed)
                .font(.callout)
                .foregroundStyle(Tone.textSecondary)
                .lineLimit(2)
            Toggle(isOn: isOn) {
                Label {
                    Text(verbatim: tr("Maria may read this", "Maria darf lesen"))
                } icon: {
                    Image(systemName: isOn.wrappedValue ? "eye" : "lock")
                }
                .foregroundStyle(Tone.textPrimary)
            }
            .toggleStyle(.switch)
            .tint(Tone.actionFill)
            .accessibilityLabel(Text(verbatim: tr("Maria may read: \(heading)", "Maria darf lesen: \(heading)")))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private var privacyButtons: some View {
        VStack(spacing: Gap.xs) {
            Button { savePrivacy(allPrivate: false) } label: {
                Text(verbatim: tr("Save choice", "Auswahl speichern"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .keyboardShortcut(.defaultAction)
            Button { savePrivacy(allPrivate: true) } label: {
                Text(verbatim: tr("Keep all private", "Alles privat"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.secondaryAction)
        }
        .padding(.horizontal, Gap.page)
        .padding(.top, Gap.s)
        .padding(.bottom, Gap.xs)
        .background(Tone.background.ignoresSafeArea(edges: .bottom))
    }

    // MARK: Done

    private var donePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.xl) {
                CompletionNote(title: tr("Saved in your journal", "Im Tagebuch gespeichert"), message: doneMessage)
                    .surfaceCard()
                if let care {
                    MindHelpCard(notice: care.notice)
                }
                Button { dismiss() } label: {
                    Text(verbatim: tr("Done", "Fertig"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Gap.page)
            .padding(.top, Gap.xs)
            .padding(.bottom, Gap.xl)
        }
        .scrollIndicators(.hidden)
    }

    private var doneMessage: String {
        let total = savedParts.count
        if sharedCount == 0 { return tr("Everything stays private on this device.", "Alles bleibt privat auf diesem Gerät.") }
        if sharedCount >= total { return tr("Maria may read all of it.", "Maria darf alles lesen.") }
        return tr("Maria may read \(sharedCount) of \(total) parts. The rest stays private.",
                  "Maria darf \(sharedCount) von \(total) Teilen lesen. Der Rest bleibt privat.")
    }

    // MARK: Logic

    private static func texts(_ drafts: [Draft]) -> [String] {
        drafts.map { $0.text.trimmed }.filter { !$0.isEmpty }
    }

    private var isDirty: Bool {
        Self.texts(drafts) != initialTexts || mood != initialMood || meaning != initialMeaning
    }

    private var canSave: Bool {
        drafts.contains { !$0.text.trimmed.isEmpty }
    }

    private func heading(of draft: Draft) -> String {
        if let question = draft.customQuestion { return question }
        return MindUI.heading(of: MindJournalPart(id: draft.id, promptID: draft.promptID, text: draft.text))
    }

    private func remove(_ id: UUID) {
        guard drafts.count > 1 else { return }
        withAnimation(Pace.ui) { drafts.removeAll { $0.id == id } }
    }

    /// The coach's question, once: only for a new entry without a prompt; cleared in every case.
    private func takePendingQuestion() {
        guard !didAppear else { return }
        didAppear = true
        let question = Self.pendingQuestion?.trimmed ?? ""
        Self.pendingQuestion = nil
        guard entryID == nil, promptID == nil, !question.isEmpty else { return }
        drafts = [Draft(id: UUID(), promptID: nil, customQuestion: question, text: "", sharing: .undecided)]
    }

    /// Saves the entry (parts without text are dropped) and moves on to the privacy page.
    private func save() {
        let parts: [MindJournalPart] = drafts.compactMap { draft in
            let answer = draft.text.trimmed
            guard !answer.isEmpty else { return nil }
            let text = draft.customQuestion.map { "\($0)\n\n\(answer)" } ?? answer
            return MindJournalPart(id: draft.id, promptID: draft.promptID, text: text, sharing: draft.sharing)
        }
        guard !parts.isEmpty else { return }
        let now = Date()
        let id = entryID ?? savedID ?? UUID()
        let entry = MindJournalEntry(id: id, createdAt: createdAt ?? now, updatedAt: now, parts: parts,
                                     mood: mood == 0 ? nil : mood, meaning: meaning == 0 ? nil : meaning)
        MindStore.shared.save(entry)
        savedID = id
        savedParts = parts
        for part in parts where allowed[part.id] == nil {
            allowed[part.id] = false
        }
        care = MindUI.care(in: parts.map(\.text))
        // The store works the score out again by itself shortly after a save.
        withAnimation(Pace.ui) { stage = .privacy }
    }

    private func savePrivacy(allPrivate: Bool) {
        guard let id = savedID else {
            dismiss()
            return
        }
        let store = MindStore.shared
        if allPrivate {
            store.setSharing(.keepPrivate, allPartsOf: id)
            sharedCount = 0
        } else {
            var shared = 0
            for part in savedParts {
                let isShared = allowed[part.id] == true
                if isShared { shared += 1 }
                store.setSharing(isShared ? .shared : .keepPrivate, part: part.id, entry: id)
            }
            sharedCount = shared
        }
        if care == nil { care = MindUI.care(in: savedParts.map(\.text)) }
        Haptics.play(.success)
        withAnimation(Pace.ui) { stage = .done }
    }
}
