import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import MariaCore
import BinisoftKit

/// Your rituals in one place: the morning routine, your prayers and incantations (each one tap from starting, the
/// lists one push away), the focus cycle – and one Add menu for new prayers, recordings and Maria files.
struct RitualsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var showPrayerImport = false
    @State private var isImporting = false
    @State private var pendingImport: ImportKind = .recordings

    private enum ImportKind {
        case recordings, pack
    }

    /// The empty places of this screen, in the order they are shown.
    private enum EmptyItem {
        case routine, prayers, incantations
    }

    var body: some View {
        let store = RoutineStore.shared
        let done = JournalStats.shared.digest.doneToday
        let morning = store.morning
        let routineEmpty = store.resolved(morning).activeSteps.isEmpty
        // One figure per screen (buddy design v1.0): only the first empty place shows Maria, the rest stay plain.
        let figureFor = Self.firstEmpty(routineEmpty: routineEmpty, prayers: store.prayers, incantations: store.incantations)
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header
                if routineEmpty {
                    routineEmptyState(morning)
                } else {
                    RoutineCard()
                }
                prayers(store.prayers, done: done, showsFigure: figureFor == .prayers)
                incantations(store.incantations, done: done, showsFigure: figureFor == .incantations)
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: tr("Focus cycle", "Fokuszyklus"),
                                  subtitle: tr("Work in blocks, Ultra-Rest in between", "In Blöcken arbeiten, dazwischen Ultra-Rest"))
                    FocusCycleCard()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollRevealedTitle(MainTab.rituals.title)
        .pageBackground()
        .navigationTitle(Text(verbatim: MainTab.rituals.title))
        .inlineNavigationTitle()
        .navigationDestination(for: RitualRoute.self) { route in
            switch route {
            case .prayers: PrayerListView()
            case .incantations: IncantationListView()
            case .prayer(let id): PrayerEditorView(id: id)
            case .incantation(let id): IncantationEditorView(id: id)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { addMenu }
            ToolbarItem(placement: .primaryAction) {
                Button { app.openSettings() } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showPrayerImport) {
            PrayerImportSheet()
        }
        // One importer for both kinds (two on one view get in each other's way).
        .fileImporter(isPresented: $isImporting,
                      allowedContentTypes: pendingImport == .pack ? Self.packTypes : [.audio],
                      allowsMultipleSelection: pendingImport == .recordings) { result in
            guard case .success(let urls) = result else {
                if case .failure(let error) = result { app.show(error.localizedDescription) }
                return
            }
            switch pendingImport {
            case .recordings:
                Task { @MainActor in
                    if let error = await IncantationImport.add(urls, app: app) { app.show(error) }
                }
            case .pack:
                if let url = urls.first { app.openContentPack(url) }
            }
        }
    }

    /// Maria files (".mariapack"); any data file is accepted too and checked when it is read.
    private static var packTypes: [UTType] {
        [UTType(filenameExtension: ContentPack.fileExtension), UTType.data].compactMap { $0 }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: tr("Rituals", "Rituale"))
                .eyebrowStyle()
                .foregroundStyle(Tone.textSecondary)
            Text(verbatim: tr("What you return to.", "Was dich trägt."))
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: tr("Your morning, your prayers, your words – each one tap away.",
                              "Dein Morgen, deine Gebete, deine Worte – jedes einen Tipp entfernt."))
                .font(.body)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    /// The first empty place in screen order: routine, then prayers, then incantations.
    private static func firstEmpty(routineEmpty: Bool, prayers: [Routine], incantations: [Routine]) -> EmptyItem? {
        if routineEmpty { return .routine }
        if prayers.isEmpty { return .prayers }
        if incantations.isEmpty { return .incantations }
        return nil
    }

    // MARK: Morning routine without steps

    /// The morning routine with nothing switched on: what it is for and the way into the editor (always the first
    /// empty place, so it carries the figure).
    private func routineEmptyState(_ routine: Routine) -> some View {
        BuddyEmptyState(title: tr("Your morning routine", "Deine Morgenroutine"),
                        message: routine.steps.isEmpty
                            ? tr("No steps yet. You can put your morning together in the editor.",
                                 "Noch keine Schritte. Du kannst deinen Morgen im Editor zusammenstellen.")
                            : tr("All steps are switched off. You can turn some on in the editor.",
                                 "Alle Schritte sind ausgeschaltet. Du kannst im Editor welche einschalten."),
                        pose: .explaining) {
            Button { app.sheet = .routineEditor } label: {
                Label { Text(verbatim: tr("Set up routine", "Routine einrichten")) } icon: { Image(systemName: "slider.horizontal.3") }
            }
            .buttonStyle(.primaryAction)
        }
        .surfaceCard(padding: 0)
    }

    // MARK: Add

    private var addMenu: some View {
        Menu {
            Section {
                Button {
                    let prayer = RoutineStore.shared.addPrayer(title: tr("New prayer", "Neues Gebet"))
                    app.ritualsPath.append(RitualRoute.prayer(prayer.id))
                } label: {
                    Label { Text(verbatim: tr("New prayer", "Neues Gebet")) } icon: { Image(systemName: "hands.sparkles") }
                }
                Button { showPrayerImport = true } label: {
                    Label { Text(verbatim: tr("Import prayers…", "Gebete importieren …")) } icon: { Image(systemName: "text.badge.plus") }
                }
            }
            Section {
                Button {
                    pendingImport = .recordings
                    isImporting = true
                } label: {
                    Label { Text(verbatim: tr("Add recordings…", "Aufnahmen hinzufügen …")) } icon: { Image(systemName: "waveform.badge.plus") }
                }
                Button {
                    pendingImport = .pack
                    isImporting = true
                } label: {
                    Label { Text(verbatim: tr("Open a Maria file…", "Maria-Datei öffnen …")) } icon: { Image(systemName: "shippingbox") }
                }
            }
            Section {
                Button { app.sheet = .routineEditor } label: {
                    Label { Text(verbatim: tr("Edit morning routine", "Morgenroutine bearbeiten")) } icon: { Image(systemName: "slider.horizontal.3") }
                }
            }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel(Text(verbatim: tr("Add", "Hinzufügen")))
    }

    // MARK: Prayers

    @ViewBuilder
    private func prayers(_ prayers: [Routine], done: Set<String>, showsFigure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Prayers", "Gebete"),
                          subtitle: prayers.isEmpty ? nil : progress(prayers.filter { done.contains($0.logID) }.count, of: prayers.count),
                          actionTitle: prayers.isEmpty ? nil : tr("Edit", "Bearbeiten")) {
                app.ritualsPath.append(RitualRoute.prayers)
            }
            if prayers.isEmpty {
                let text = tr("Paste your prayers as text – Maria reads them aloud, with positions and what you know by heart.",
                              "Füg deine Gebete als Text ein – Maria liest sie vor, mit Positionen und dem, was du auswendig kannst.")
                if showsFigure {
                    BuddyEmptyState(title: tr("Your prayers", "Deine Gebete"), message: text, pose: .explaining) {
                        Button { showPrayerImport = true } label: {
                            Label { Text(verbatim: tr("Import prayers", "Gebete importieren")) } icon: { Image(systemName: "plus") }
                        }
                        .buttonStyle(.primaryAction)
                    }
                    .surfaceCard(padding: 0)
                } else {
                    EmptyRitual(symbol: "hands.sparkles", text: text, actionTitle: tr("Import prayers", "Gebete importieren")) {
                        showPrayerImport = true
                    }
                }
            } else {
                RitualList {
                    ForEach(prayers) { prayer in
                        let parts = prayer.prayerStep?.prayer.parts ?? []
                        RitualListRow(title: prayer.displayTitle,
                                      detail: parts.isEmpty ? tr("No text yet", "Noch kein Text") : "≈ " + TimeCode.minutes(prayer.estimatedSeconds),
                                      done: done.contains(prayer.logID),
                                      playable: !parts.isEmpty,
                                      open: { app.ritualsPath.append(RitualRoute.prayer(prayer.id)) },
                                      start: { app.startRoutine(context: context, id: prayer.id) })
                        if prayer.id != prayers.last?.id { RitualDivider() }
                    }
                }
            }
        }
    }

    // MARK: Incantations

    @ViewBuilder
    private func incantations(_ incantations: [Routine], done: Set<String>, showsFigure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Incantations", "Incantations"),
                          subtitle: incantations.isEmpty ? nil : progress(incantations.filter { done.contains($0.logID) }.count, of: incantations.count),
                          actionTitle: incantations.isEmpty ? nil : tr("Edit", "Bearbeiten")) {
                app.ritualsPath.append(RitualRoute.incantations)
            }
            if incantations.isEmpty {
                let text = tr("Add your recordings – each one plays on its own, here and on your watch.",
                              "Füg deine Aufnahmen hinzu – jede spielt für sich, hier und auf deiner Watch.")
                if showsFigure {
                    BuddyEmptyState(title: tr("Your incantations", "Deine Incantations"), message: text, pose: .explaining) {
                        Button {
                            pendingImport = .recordings
                            isImporting = true
                        } label: {
                            Label { Text(verbatim: tr("Add recordings", "Aufnahmen hinzufügen")) } icon: { Image(systemName: "plus") }
                        }
                        .buttonStyle(.primaryAction)
                    }
                    .surfaceCard(padding: 0)
                } else {
                    EmptyRitual(symbol: "megaphone", text: text, actionTitle: tr("Add recordings", "Aufnahmen hinzufügen")) {
                        pendingImport = .recordings
                        isImporting = true
                    }
                }
            } else {
                RitualList {
                    ForEach(incantations) { incantation in
                        let playable = RoutineStore.shared.isPlayable(incantation)
                        RitualListRow(title: incantation.displayTitle,
                                      detail: playable ? "≈ " + TimeCode.minutes(incantation.estimatedSeconds)
                                                       : tr("Recording not on this device", "Aufnahme nicht auf diesem Gerät"),
                                      done: done.contains(incantation.logID),
                                      playable: playable,
                                      open: { app.ritualsPath.append(RitualRoute.incantation(incantation.id)) },
                                      start: { app.startRoutine(context: context, id: incantation.id) })
                        if incantation.id != incantations.last?.id { RitualDivider() }
                    }
                }
            }
        }
    }

    private func progress(_ done: Int, of count: Int) -> String {
        done == 0 ? (count == 1 ? tr("1 in your list", "1 in deiner Liste") : tr("\(count) in your list", "\(count) in deiner Liste"))
                  : tr("\(done) of \(count) today", "\(done) von \(count) heute")
    }
}

/// A calm card of ritual rows.
private struct RitualList<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .padding(.vertical, 4)
        .surfaceCard(padding: 0)
    }
}

/// The line between two ritual rows, starting where the names start.
private struct RitualDivider: View {
    var body: some View {
        Rectangle()
            .fill(Tone.divider)
            .frame(height: 1)
            .padding(.leading, 68)
            .accessibilityHidden(true)
    }
}

/// One prayer or incantation: a play button that starts it right away, the name (opens it), done today.
private struct RitualListRow: View {
    let title: String
    let detail: String
    let done: Bool
    let playable: Bool
    let open: () -> Void
    let start: () -> Void

    var body: some View {
        // Done or not playable: a quiet circle; otherwise the action colour. The state is also in the symbol and words.
        let quiet = done || !playable
        HStack(spacing: 12) {
            Button(action: start) {
                Image(systemName: done ? "checkmark" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(done ? Tone.onSubtle : (playable ? Tone.actionForeground : Tone.textSecondary))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(quiet ? Tone.subtleSurface : Tone.actionFill))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!playable)
            .accessibilityLabel(Text(verbatim: tr("Start \(title)", "\(title) starten")))
            Button(action: open) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(done ? Tone.textSecondary : Tone.textPrimary)
                            .lineLimit(2)
                        Text(verbatim: done ? tr("Done today", "Heute erledigt") + " · " + detail : detail)
                            .font(.caption)
                            .foregroundStyle(Tone.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Tone.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(verbatim: tr("Opens it to edit", "Öffnet es zum Bearbeiten")))
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
    }
}

/// An empty ritual list: what it is for and the one button that fills it.
private struct EmptyRitual: View {
    let symbol: String
    let text: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Tone.accentText)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                Text(verbatim: text)
                    .font(.subheadline)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: action) {
                Label { Text(verbatim: actionTitle) } icon: { Image(systemName: "plus") }
            }
            .buttonStyle(.secondaryAction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
    }
}
