import SwiftUI
import MariaCore
import BinisoftKit

// MARK: - List

/// Every journal entry, newest first, grouped by month, with a search over the texts. Swipe (or the context menu
/// on the Mac) to delete – after a confirmation.
struct MindJournalListView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var pendingDeletion: UUID?

    private struct Month {
        let start: Date
        let entries: [MindJournalEntry]
    }

    var body: some View {
        let store = MindStore.shared
        let months = Self.months(filtered(store.entries))
        List {
            if store.entries.isEmpty {
                Section {
                    // The list's one figure, only while there is nothing yet.
                    BuddyEmptyState(title: tr("Your journal is empty", "Dein Tagebuch ist leer"),
                                    message: tr("Write freely or answer a question. After each entry you choose what Maria may read.",
                                                "Schreib frei oder beantworte eine Frage. Nach jedem Eintrag wählst du, was Maria lesen darf."),
                                    pose: .idle) {
                        Button { app.sheet = .mindWrite(nil) } label: {
                            Text(verbatim: tr("Write an entry", "Eintrag schreiben"))
                        }
                        .buttonStyle(.primaryAction)
                    }
                    .listRowBackground(Color.clear)
                }
            } else if months.isEmpty {
                Section {
                    Text(verbatim: tr("No entry contains “\(query.trimmed)”.", "Kein Eintrag enthält „\(query.trimmed)“."))
                        .foregroundStyle(Tone.textSecondary)
                        .listRowBackground(Tone.surface)
                }
            }
            ForEach(months, id: \.start) { month in
                Section {
                    ForEach(month.entries) { entry in
                        NavigationLink(value: MindRoute.entry(entry.id)) {
                            MindEntryRow(entry: entry)
                        }
                        .listRowBackground(Tone.surface)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button { pendingDeletion = entry.id } label: {
                                Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
                            }
                            .tint(.red)
                        }
                        .contextMenu {
                            Button { app.sheet = .mindEditEntry(entry.id) } label: {
                                Label { Text(verbatim: tr("Edit", "Bearbeiten")) } icon: { Image(systemName: "pencil") }
                            }
                            Button(role: .destructive) { pendingDeletion = entry.id } label: {
                                Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
                            }
                        }
                    }
                } header: {
                    Text(verbatim: MindUI.monthTitle(month.start))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .searchable(text: $query, prompt: Text(verbatim: tr("Search the journal", "Im Tagebuch suchen")))
        .navigationTitle(Text(verbatim: tr("Journal", "Tagebuch")))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .mindWrite(nil) } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel(Text(verbatim: tr("New entry", "Neuer Eintrag")))
            }
        }
        .task { MindStore.shared.load() }
        .confirmationDialog(Text(verbatim: tr("Delete this entry?", "Diesen Eintrag löschen?")),
                            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
                            titleVisibility: .visible) {
            Button(role: .destructive) {
                if let id = pendingDeletion { MindStore.shared.delete(entryID: id) }
                pendingDeletion = nil
            } label: {
                Text(verbatim: tr("Delete", "Löschen"))
            }
            Button(role: .cancel) { pendingDeletion = nil } label: {
                Text(verbatim: tr("Cancel", "Abbrechen"))
            }
        } message: {
            Text(verbatim: tr("It is removed from this device. This can’t be undone.",
                              "Er wird von diesem Gerät gelöscht. Das lässt sich nicht rückgängig machen."))
        }
    }

    private func filtered(_ entries: [MindJournalEntry]) -> [MindJournalEntry] {
        let text = query.trimmed
        guard !text.isEmpty else { return entries }
        return entries.filter { entry in
            entry.parts.contains { part in
                part.text.localizedStandardContains(text) || MindUI.heading(of: part).localizedStandardContains(text)
            }
        }
    }

    private static func months(_ entries: [MindJournalEntry]) -> [Month] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: entries) { entry in
            calendar.dateInterval(of: .month, for: entry.createdAt)?.start ?? calendar.startOfDay(for: entry.createdAt)
        }
        return grouped
            .map { Month(start: $0.key, entries: $0.value.sorted { $0.createdAt > $1.createdAt }) }
            .sorted { $0.start > $1.start }
    }
}

// MARK: - Entry

/// One entry: every part with its heading and who may read it (tap the label to change it), the two ratings, and
/// edit or delete.
struct MindEntryView: View {
    let entryID: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if let entry = MindStore.shared.entry(entryID) {
                content(entry)
            } else {
                ContentUnavailableView {
                    Label { Text(verbatim: tr("Entry deleted", "Eintrag gelöscht")) } icon: { Image(systemName: "trash") }
                }
            }
        }
        .pageBackground()
        .navigationTitle(Text(verbatim: MindStore.shared.entry(entryID).map { MindUI.shortDate($0.createdAt) } ?? tr("Journal", "Tagebuch")))
        .inlineNavigationTitle()
        .confirmationDialog(Text(verbatim: tr("Delete this entry?", "Diesen Eintrag löschen?")),
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(role: .destructive) {
                MindStore.shared.delete(entryID: entryID)
                dismiss()
            } label: {
                Text(verbatim: tr("Delete", "Löschen"))
            }
            Button(role: .cancel) {} label: {
                Text(verbatim: tr("Cancel", "Abbrechen"))
            }
        } message: {
            Text(verbatim: tr("It is removed from this device. This can’t be undone.",
                              "Er wird von diesem Gerät gelöscht. Das lässt sich nicht rückgängig machen."))
        }
    }

    private func content(_ entry: MindJournalEntry) -> some View {
        let written = entry.parts.filter { !$0.text.trimmed.isEmpty }
        return ScrollView {
            VStack(alignment: .leading, spacing: Gap.xl) {
                header(entry)
                ForEach(written) { part in
                    partCard(part)
                }
                Text(verbatim: tr("Private parts stay on this device only. Tap a lock or an eye to change who may read a part.",
                                  "Private Teile bleiben nur auf diesem Gerät. Tipp auf ein Schloss oder ein Auge, um zu ändern, wer einen Teil lesen darf."))
                    .font(.footnote)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Gap.page)
            .padding(.top, 6)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .mindEditEntry(entryID) } label: { Image(systemName: "pencil") }
                    .accessibilityLabel(Text(verbatim: tr("Edit entry", "Eintrag bearbeiten")))
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { MindStore.shared.setSharing(.shared, allPartsOf: entryID) } label: {
                        Label { Text(verbatim: tr("Maria may read all of it", "Maria darf alles lesen")) } icon: { Image(systemName: "eye") }
                    }
                    Button { MindStore.shared.setSharing(.keepPrivate, allPartsOf: entryID) } label: {
                        Label { Text(verbatim: tr("Keep all private", "Alles privat")) } icon: { Image(systemName: "lock") }
                    }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label { Text(verbatim: tr("Delete entry", "Eintrag löschen")) } icon: { Image(systemName: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(Text(verbatim: tr("More", "Mehr")))
            }
        }
    }

    private func header(_ entry: MindJournalEntry) -> some View {
        VStack(alignment: .leading, spacing: Gap.xs) {
            Text(verbatim: MindUI.dayTitle(entry.createdAt) + " · " + MindUI.time(entry.createdAt))
                .eyebrowStyle()
                .foregroundStyle(Tone.textSecondary)
            HStack(spacing: Gap.m) {
                if let raw = entry.mood, let mood = Mood(rawValue: raw) {
                    Label { Text(verbatim: mood.title) } icon: { Image(systemName: mood.symbol).foregroundStyle(mood.color) }
                        .accessibilityLabel(Text(verbatim: tr("Mood: \(mood.title)", "Stimmung: \(mood.title)")))
                }
                if let meaning = entry.meaning, (1...5).contains(meaning) {
                    let label = MindUI.meaningLabels[meaning - 1]
                    Label { Text(verbatim: tr("Meaning: \(label)", "Sinn: \(label)")) } icon: { Image(systemName: "heart.text.square") }
                }
            }
            .font(.subheadline)
            .foregroundStyle(Tone.textPrimary)
        }
    }

    private func partCard(_ part: MindJournalPart) -> some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Text(verbatim: MindUI.heading(of: part))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.accentText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Gap.xs)
                sharingMenu(part)
            }
            Text(verbatim: part.text)
                .font(.body)
                .foregroundStyle(Tone.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private func sharingMenu(_ part: MindJournalPart) -> some View {
        let label = MindSharingLabel(sharing: part.sharing)
        return Menu {
            Button { MindStore.shared.setSharing(.shared, part: part.id, entry: entryID) } label: {
                Label { Text(verbatim: tr("Maria may read this", "Maria darf das lesen")) } icon: { Image(systemName: "eye") }
            }
            Button { MindStore.shared.setSharing(.keepPrivate, part: part.id, entry: entryID) } label: {
                Label { Text(verbatim: tr("Private", "Privat")) } icon: { Image(systemName: "lock") }
            }
        } label: {
            label
                .padding(.horizontal, Gap.xs)
                .padding(.vertical, Gap.xxs)
                .background(Capsule().fill(Tone.subtleSurface))
                .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(verbatim: tr("Who may read this part: \(label.title)", "Wer diesen Teil lesen darf: \(label.title)")))
        .accessibilityHint(Text(verbatim: tr("Changes it", "Ändert das")))
    }
}
