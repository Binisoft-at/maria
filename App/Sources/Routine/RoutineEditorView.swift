import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import MariaCore
import BinisoftKit

/// The routine (or prayer of your list) being edited – every change is saved shortly after (UserDefaults + iCloud
/// key-value store).
@MainActor
@Observable
final class RoutineDraft {
    var routine: Routine {
        didSet { if routine != oldValue { scheduleSave() } }
    }

    @ObservationIgnored let routineID: String
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private(set) var hasPendingSave = false

    init(id: String = Routine.morningID) {
        routineID = id
        routine = RoutineStore.shared.routine(id) ?? Routine.prayer(id: id, title: "")
    }

    private func scheduleSave() {
        saveTask?.cancel()
        hasPendingSave = true
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self else { return }
            self.saveNow()
        }
    }

    /// Saves an edit that is still on its way. Without one nothing is written – closing the editor must never put an
    /// older copy back over a change that came from another device meanwhile.
    func saveNow() {
        guard hasPendingSave else { return }
        saveTask?.cancel()
        saveTask = nil
        hasPendingSave = false
        RoutineStore.shared.save(routine)
    }

    /// The store changed (other device, reset) – take it over unless an edit is still on its way.
    func adoptStore() {
        guard !hasPendingSave, let stored = RoutineStore.shared.routine(routineID), routine != stored else { return }
        routine = stored
        saveTask?.cancel()
        hasPendingSave = false
    }

    func step(_ id: String) -> RoutineStep? {
        routine.steps.first { $0.id == id }
    }

    func update(_ id: String, _ change: (inout RoutineStep) -> Void) {
        guard let i = routine.steps.firstIndex(where: { $0.id == id }) else { return }
        change(&routine.steps[i])
    }

    /// Deletes audio files no step uses any more.
    func releaseFiles(_ names: [String]) {
        let used = Set(RoutineAudio.names(in: routine))
        for name in names where !used.contains(name) {
            RoutineAudio.remove(name)
        }
    }
}

// MARK: - Routine

/// The morning routine's steps, voice and reminder. Lives in Settings and as a sheet (Today card, run screen).
struct RoutineEditorView: View {
    @State private var draft = RoutineDraft()
    @State private var showReset = false
    @State private var openStep: String?
    /// Steps waiting for "Delete?" – they hold your own text or recordings.
    @State private var pendingDelete: [String] = []
    /// Weekday chips grow with the text size.
    @ScaledMetric(relativeTo: .footnote) private var dayChipHeight: CGFloat = 34
    #if os(iOS)
    /// "Reorder": the steps show drag handles.
    @State private var editMode: EditMode = .inactive
    #endif
    #if DEBUG
    /// Screenshot mode: the editor opens in reorder mode.
    static var debugReorder = false
    #endif

    var body: some View {
        Form {
            stepsSection
            guidanceSection
            reminderSection
            #if os(iOS)
            RoutineAlarmSection(reminder: draft.routine.reminder)
            #endif
            Section {
                Button(role: .destructive) { showReset = true } label: {
                    Label { Text(verbatim: tr("Reset to default", "Auf Standard zurücksetzen")) } icon: { Image(systemName: "arrow.counterclockwise") }
                }
            } footer: {
                Text(verbatim: tr("Brings back water, cold shower, teeth, plank, breathing, prayer and incantations. Your reminder and audio files stay.",
                                  "Holt Wasser, kalte Dusche, Zähne, Plank, Atmung, Gebet und Incantations zurück. Erinnerung und Audiodateien bleiben."))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(Text(verbatim: draft.routine.displayTitle))
        .inlineNavigationTitle()
        .navigationDestination(item: $openStep) { id in
            RoutineStepEditor(draft: draft, stepID: id)
        }
        .confirmationDialog(Text(verbatim: tr("Reset the routine?", "Routine zurücksetzen?")), isPresented: $showReset, titleVisibility: .visible) {
            Button(role: .destructive) {
                draft.saveNow()
                RoutineStore.shared.reset()
                draft.adoptStore()
            } label: { Text(verbatim: tr("Reset", "Zurücksetzen")) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
        } message: {
            Text(verbatim: tr("Your own steps and settings are replaced by the default routine.", "Deine eigenen Schritte und Einstellungen werden durch die Standard-Routine ersetzt."))
        }
        .confirmationDialog(Text(verbatim: tr("Delete this step?", "Diesen Schritt löschen?")),
                            isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } }),
                            titleVisibility: .visible) {
            Button(role: .destructive) {
                let ids = pendingDelete
                pendingDelete = []
                remove(ids: ids)
            } label: { Text(verbatim: tr("Delete", "Löschen")) }
            Button(role: .cancel) { pendingDelete = [] } label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
        } message: {
            Text(verbatim: tr("Its text, recordings and affirmations are deleted too. To keep them, turn the step off instead.",
                              "Sein Text, Aufnahmen und Affirmationen werden mit gelöscht. Um sie zu behalten, schalte den Schritt stattdessen aus."))
        }
        .onReceive(NotificationCenter.default.publisher(for: .mariaRoutineChanged)) { _ in
            draft.adoptStore()
        }
        .onDisappear { draft.saveNow() }
        #if os(iOS)
        .environment(\.editMode, $editMode)
        #endif
        #if os(iOS) && DEBUG
        .onAppear { if Self.debugReorder { editMode = .active } }
        #endif
    }

    /// Reordering on iPhone and iPad: drag handles on every step.
    private var isReordering: Bool {
        #if os(iOS)
        return editMode.isEditing
        #else
        return false
        #endif
    }

    private func toggleReorder() {
        #if os(iOS)
        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
        Haptics.play(.selection)
        #endif
    }

    /// "Move up" / "Move down" in a step's menu – reordering without dragging.
    private func move(_ id: String, by offset: Int) {
        guard let i = draft.routine.steps.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard draft.routine.steps.indices.contains(j) else { return }
        withAnimation { draft.routine.steps.swapAt(i, j) }
        Haptics.play(.selection)
    }

    // MARK: Steps

    private var stepsSection: some View {
        Section {
            if draft.routine.steps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "sunrise")
                        .font(.title)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(verbatim: tr("No steps yet", "Noch keine Schritte"))
                        .font(.headline)
                    Text(verbatim: tr("Add a step below – or bring back the default morning with “Reset to default”.",
                                      "Füge unten einen Schritt hinzu – oder hol mit „Auf Standard zurücksetzen“ den Standard-Morgen zurück."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
            ForEach(draft.routine.steps) { step in
                let position = draft.routine.steps.firstIndex { $0.id == step.id } ?? 0
                let count = draft.routine.steps.count
                stepRow(step)
                    .deleteDisabled(isReordering)
                    .contextMenu {
                        Button { toggle(step.id) } label: {
                            Label { Text(verbatim: step.isEnabled ? tr("Turn off", "Ausschalten") : tr("Turn on", "Einschalten")) } icon: {
                                Image(systemName: step.isEnabled ? "circle" : "checkmark.circle")
                            }
                        }
                        if position > 0 {
                            Button { move(step.id, by: -1) } label: {
                                Label { Text(verbatim: tr("Move up", "Nach oben")) } icon: { Image(systemName: "arrow.up") }
                            }
                        }
                        if position < count - 1 {
                            Button { move(step.id, by: 1) } label: {
                                Label { Text(verbatim: tr("Move down", "Nach unten")) } icon: { Image(systemName: "arrow.down") }
                            }
                        }
                        Button { duplicate(step) } label: {
                            Label { Text(verbatim: tr("Duplicate", "Duplizieren")) } icon: { Image(systemName: "plus.square.on.square") }
                        }
                        Button(role: .destructive) { delete(ids: [step.id]) } label: {
                            Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
                        }
                    }
            }
            .onMove { draft.routine.steps.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { offsets in
                delete(ids: offsets.map { draft.routine.steps[$0].id })
            }
            #if os(iOS)
            // Reordering, easy to find: drag handles on every step.
            if draft.routine.steps.count > 1 {
                Button { toggleReorder() } label: {
                    Label {
                        Text(verbatim: isReordering ? tr("Done reordering", "Reihenfolge fertig") : tr("Change order", "Reihenfolge ändern"))
                    } icon: { Image(systemName: isReordering ? "checkmark" : "arrow.up.arrow.down") }
                }
            }
            #endif
            Menu {
                ForEach(RoutineStepKind.allCases) { kind in
                    Button { add(kind) } label: {
                        Label {
                            Text(verbatim: kind.title)
                            Text(verbatim: kind.hint)
                        } icon: { Image(systemName: kind.symbol) }
                    }
                }
            } label: {
                Label { Text(verbatim: tr("Add step", "Schritt hinzufügen")) } icon: { Image(systemName: "plus") }
            }
        } header: {
            HStack {
                Text(verbatim: tr("Steps", "Schritte"))
                Spacer()
                // A prayer step linked to your prayer list counts with that prayer's length.
                Text(verbatim: "≈ " + TimeCode.minutes(RoutineStore.shared.resolved(draft.routine).estimatedSeconds))
                    .monospacedDigit()
                #if os(iOS)
                if draft.routine.steps.count > 1 {
                    Button { toggleReorder() } label: {
                        Label {
                            Text(verbatim: isReordering ? tr("Done", "Fertig") : tr("Reorder", "Reihenfolge"))
                        } icon: { Image(systemName: isReordering ? "checkmark" : "arrow.up.arrow.down") }
                            .font(.footnote.weight(.semibold))
                            .textCase(nil)
                    }
                    .buttonStyle(.borderless)
                    .padding(.leading, 6)
                }
                #endif
            }
        } footer: {
            #if os(iOS)
            Text(verbatim: tr("Tap the circle to turn a step off for now. To change the order, tap “Reorder” and drag the handles – or touch and hold a step.",
                              "Tipp auf den Kreis, um einen Schritt vorerst auszuschalten. Für die Reihenfolge tipp auf „Reihenfolge“ und zieh an den Griffen – oder halte einen Schritt gedrückt."))
            #else
            Text(verbatim: tr("Click the circle to turn a step off for now. Drag a step to change the order – or use Move up and Move down in its menu.",
                              "Klick auf den Kreis, um einen Schritt vorerst auszuschalten. Zieh einen Schritt, um die Reihenfolge zu ändern – oder nutze Nach oben und Nach unten in seinem Menü."))
            #endif
        }
    }

    private func stepRow(_ step: RoutineStep) -> some View {
        let linked = Self.linkedPrayer(of: step)
        let isEmpty = linked?.prayerStep.map { $0.prayer.parts.isEmpty } ?? step.isEmpty
        return HStack(spacing: 12) {
            Button { toggle(step.id) } label: {
                Image(systemName: step.isEnabled ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(step.isEnabled ? Tone.accentText : Tone.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            // VoiceOver: which step this switch is for, not just "On".
            .accessibilityLabel(Text(verbatim: step.displayTitle))
            .accessibilityValue(Text(verbatim: step.isEnabled ? tr("On", "An") : tr("Off", "Aus")))
            NavigationLink {
                RoutineStepEditor(draft: draft, stepID: step.id)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: step.symbol)
                        .font(.body)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(step.effect.palette.middle.opacity(0.22)))
                        .foregroundStyle(step.effect.palette.middle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: step.displayTitle)
                            .font(.body.weight(.medium))
                        Text(verbatim: Self.summary(step, linked: linked))
                            .font(.caption)
                            .foregroundStyle(isEmpty ? Tone.warningText : Tone.textSecondary)
                            .lineLimit(2)
                    }
                }
                .opacity(step.isEnabled ? 1 : 0.45)
            }
        }
    }

    /// The prayer of your prayer list a prayer step uses.
    static func linkedPrayer(of step: RoutineStep) -> Routine? {
        guard step.kind == .prayer, step.prayer.isLinked else { return nil }
        return RoutineStore.shared.prayers.first { $0.id == step.prayer.source }
    }

    static func summary(_ step: RoutineStep, linked: Routine? = nil) -> String {
        // Linked to your prayer list: the step's own parts are empty – show the prayer it uses.
        if let linked, let source = linked.prayerStep {
            return linked.displayTitle + " · " + PrayerListView.summary(source)
        }
        if step.isEmpty {
            return step.kind == .prayer
                ? tr("No text yet – add it here", "Noch kein Text – hier hinzufügen")
                : tr("Nothing to play yet – add it here", "Noch nichts zum Abspielen – hier hinzufügen")
        }
        var parts: [String] = []
        switch step.kind {
        case .check:
            parts.append(step.kind.title)
        case .timer:
            parts.append(TimeCode.clock(Double(step.seconds)))
            if step.cueEvery > 0 { parts.append(tr("time every \(step.cueEvery) s", "Zeit alle \(step.cueEvery) s")) }
        case .challenge:
            parts.append(tr("goal \(TimeCode.clock(Double(step.seconds)))", "Ziel \(TimeCode.clock(Double(step.seconds)))"))
        case .breathing:
            parts.append(tr("\(step.breathing.rounds) rounds × \(step.breathing.breaths)", "\(step.breathing.rounds) Runden × \(step.breathing.breaths)"))
            parts.append("≈ " + TimeCode.minutes(step.estimatedSeconds))
        case .prayer:
            let count = step.prayer.parts.count
            parts.append(count == 1 ? tr("1 part", "1 Teil") : tr("\(count) parts", "\(count) Teile"))
            parts.append(step.prayer.mode.title)
        case .audio:
            let files = step.affirmations.files.count
            let lines = step.affirmations.lines.count
            if files > 0 { parts.append(files == 1 ? tr("1 recording", "1 Aufnahme") : tr("\(files) recordings", "\(files) Aufnahmen")) }
            if lines > 0 { parts.append(lines == 1 ? tr("1 affirmation", "1 Affirmation") : tr("\(lines) affirmations", "\(lines) Affirmationen")) }
        }
        if step.music.isOn { parts.append("♪ " + step.music.displayTitle) }
        return parts.joined(separator: " · ")
    }

    private func toggle(_ id: String) {
        draft.update(id) { $0.isEnabled.toggle() }
        Haptics.play(.selection)
    }

    private func add(_ kind: RoutineStepKind) {
        let step = Routine.newStep(kind)
        draft.routine.steps.append(step)
        openStep = step.id
    }

    private func duplicate(_ step: RoutineStep) {
        guard let i = draft.routine.steps.firstIndex(where: { $0.id == step.id }) else { return }
        var copy = step
        copy.id = UUID().uuidString
        copy.title = step.displayTitle
        draft.routine.steps.insert(copy, at: i + 1)
    }

    /// Steps with your own prayer text, recordings or affirmations are only deleted after asking.
    private func delete(ids: [String]) {
        let steps = draft.routine.steps.filter { ids.contains($0.id) }
        if steps.contains(where: Self.hasOwnContent) {
            pendingDelete = ids
        } else {
            remove(ids: ids)
        }
    }

    private static func hasOwnContent(_ step: RoutineStep) -> Bool {
        switch step.kind {
        case .prayer: return !step.prayer.parts.isEmpty
        case .audio: return !step.affirmations.isEmpty
        default: return false
        }
    }

    private func remove(ids: [String]) {
        let removed = draft.routine.steps.filter { ids.contains($0.id) }
        draft.routine.steps.removeAll { ids.contains($0.id) }
        draft.releaseFiles(removed.flatMap { step in
            step.affirmations.files.map(\.id) + (step.music.source == .file ? [step.music.value] : [])
        })
    }

    // MARK: Voice

    private var guidanceSection: some View {
        Section {
            Toggle(isOn: $draft.routine.voice) {
                Label { Text(verbatim: tr("Spoken guidance", "Gesprochene Anleitung")) } icon: { Image(systemName: "speaker.wave.2") }
            }
        } footer: {
            Text(verbatim: tr("Step names, the time and breathing cues. Prayers and affirmations are read aloud as set in their step.",
                              "Schrittnamen, Zeitansagen und Atemkommandos. Gebete und Affirmationen werden so vorgelesen, wie im Schritt eingestellt."))
        }
    }

    // MARK: Reminder

    private static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    /// The full name for VoiceOver ("Monday", not "Mo").
    private static func weekdayName(_ day: Int) -> String {
        let names = Calendar.current.weekdaySymbols
        let i = max(0, min(names.count - 1, day - 1))
        return names.isEmpty ? weekdayTitle(day) : names[i]
    }

    private static func weekdayTitle(_ day: Int) -> String {
        let en = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
        let de = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
        let i = max(0, min(6, day - 1))
        return tr(en[i], de[i])
    }

    private var reminderSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { draft.routine.reminder.isEnabled },
                set: { on in
                    draft.routine.reminder.isEnabled = on
                    if on { Task { _ = await NotificationService.shared.requestAuthorization() } }
                }
            )) {
                Label { Text(verbatim: tr("Reminder", "Erinnerung")) } icon: { Image(systemName: "bell") }
            }
            if draft.routine.reminder.isEnabled {
                DatePicker(selection: Binding(
                    get: { Calendar.current.date(bySettingHour: draft.routine.reminder.hour, minute: draft.routine.reminder.minute, second: 0, of: Date()) ?? Date() },
                    set: {
                        let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                        draft.routine.reminder.hour = c.hour ?? 6
                        draft.routine.reminder.minute = c.minute ?? 30
                    }
                ), displayedComponents: .hourAndMinute) {
                    Text(verbatim: tr("Time", "Uhrzeit"))
                }
                HStack(spacing: 6) {
                    ForEach(Self.weekdayOrder, id: \.self) { day in
                        let days = draft.routine.reminder.weekdays
                        let isOn = days.isEmpty || days.contains(day)
                        Button { toggleDay(day) } label: {
                            Text(verbatim: Self.weekdayTitle(day))
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(maxWidth: .infinity, minHeight: dayChipHeight)
                                .background(Circle().fill(isOn ? Tone.actionFill : Tone.subtleSurface))
                                .foregroundStyle(isOn ? Tone.actionForeground : Tone.onSubtle)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text(verbatim: Self.weekdayName(day)))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(verbatim: tr("Reminder", "Erinnerung"))
        } footer: {
            Text(verbatim: tr("Straight after your alarm: Shortcuts app → Automation → “Alarm is stopped” → Maria: Start morning routine.",
                              "Nach dem Wecker automatisch: Kurzbefehle-App → Automation → „Wecker wird gestoppt“ → Maria: Morgenroutine starten."))
        }
    }

    private func toggleDay(_ day: Int) {
        var days = Set(draft.routine.reminder.weekdays.isEmpty ? Self.weekdayOrder : draft.routine.reminder.weekdays)
        if days.contains(day) {
            guard days.count > 1 else { return }
            days.remove(day)
        } else {
            days.insert(day)
        }
        draft.routine.reminder.weekdays = days.count == 7 ? [] : days.sorted()
        Haptics.play(.selection)
    }
}

/// The editor as a sheet with its own navigation.
struct RoutineEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RoutineEditorView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { dismiss() } label: { Text(verbatim: tr("Done", "Fertig")) }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 640, idealHeight: 760)
        #endif
    }
}

// MARK: - One step

struct RoutineStepEditor: View {
    @Bindable var draft: RoutineDraft
    let stepID: String

    var body: some View {
        if let step = draft.step(stepID) {
            RoutineStepForm(draft: draft, step: Binding(
                get: { draft.step(stepID) ?? step },
                set: { new in draft.update(stepID) { $0 = new } }
            ))
        } else {
            ContentUnavailableView {
                Label { Text(verbatim: tr("Step deleted", "Schritt gelöscht")) } icon: { Image(systemName: "trash") }
            }
        }
    }
}

private enum ImportTarget {
    case recordings
    case music
}

private struct RoutineStepForm: View {
    @Bindable var draft: RoutineDraft
    @Binding var step: RoutineStep
    @State private var isImporting = false
    @State private var importTarget = ImportTarget.recordings
    @State private var importError: String?
    @State private var showFreeMusic = false
    @State private var showMusicApp = false
    @State private var showPaste = false
    @State private var openPart: String?
    @ScaledMetric(relativeTo: .title3) private var symbolCell: CGFloat = 44
    @ScaledMetric(relativeTo: .footnote) private var chipHeight: CGFloat = 32
    @ScaledMetric(relativeTo: .footnote) private var chipWidth: CGFloat = 52

    static let symbols = [
        "drop.fill", "cup.and.saucer.fill", "shower.fill", "snowflake", "mouth.fill", "figure.core.training",
        "figure.strengthtraining.traditional", "figure.yoga", "figure.walk", "figure.run", "dumbbell.fill", "wind",
        "lungs.fill", "hands.sparkles", "megaphone.fill", "music.note", "book.fill", "pencil.and.scribble",
        "list.bullet.clipboard", "pills.fill", "bed.double.fill", "sunrise.fill", "sun.max.fill", "leaf.fill",
        "heart.fill", "brain.head.profile", "bolt.fill", "flame.fill", "timer", "checkmark.circle",
    ]

    var body: some View {
        Form {
            basics
            switch step.kind {
            case .check: EmptyView()
            case .timer: timerSection
            case .challenge: challengeSection
            case .breathing: breathingSection
            case .prayer: prayerSections
            case .audio: audioSections
            }
            if step.kind == .timer || step.kind == .challenge || step.kind == .audio {
                musicSection
            }
            if !draft.routine.isPrayer && !draft.routine.isIncantation {
                Section {
                    Toggle(isOn: $step.isEnabled) {
                        Text(verbatim: tr("Part of the routine", "Teil der Routine"))
                    }
                } footer: {
                    Text(verbatim: tr("Off: the step stays here but is left out for now.", "Aus: Der Schritt bleibt hier, wird aber vorerst ausgelassen."))
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Text(verbatim: step.displayTitle))
        .inlineNavigationTitle()
        .navigationDestination(item: $openPart) { id in
            PrayerPartEditor(part: Binding(
                get: { step.prayer.parts.first { $0.id == id } ?? PrayerPart(id: id) },
                set: { new in
                    if let i = step.prayer.parts.firstIndex(where: { $0.id == id }) { step.prayer.parts[i] = new }
                }
            ))
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.audio], allowsMultipleSelection: importTarget == .recordings) { result in
            handleImport(result)
        }
        .sheet(isPresented: $showFreeMusic) {
            FreeMusicPicker(onPick: { music in setMusic(music) }, volume: step.music.isOn ? step.music.volume : 0.5)
        }
        #if os(iOS)
        .sheet(isPresented: $showMusicApp) {
            MusicLibraryPicker { music in setMusic(music) }
        }
        #endif
        // Pushed inside the editor's own navigation – no sheet on top of a sheet.
        .navigationDestination(isPresented: $showPaste) {
            PrayerPasteView(hasParts: !step.prayer.parts.isEmpty, onImportList: { prayers in
                // Several prayers: they go to your prayer list; the morning routine uses the first one.
                let linkFirst = !draft.routine.isPrayer
                let added = RoutineStore.shared.importPrayers(prayers, linkMorning: nil)
                if linkFirst, let first = added.first {
                    step.prayer.source = first.id
                    step.prayer.parts = []
                }
            }) { parts, replace in
                let fresh = parts.map { part -> PrayerPart in
                    var copy = part
                    copy.id = UUID().uuidString
                    return copy
                }
                if replace {
                    step.prayer.parts = fresh
                } else {
                    step.prayer.parts += fresh
                }
            }
        }
        .alert(Text(verbatim: tr("Couldn’t add the file", "Datei konnte nicht hinzugefügt werden")), isPresented: Binding(
            get: { importError != nil }, set: { if !$0 { importError = nil } }
        )) {
            Button(role: .cancel) {} label: { Text(verbatim: "OK") }
        } message: {
            Text(verbatim: importError ?? "")
        }
    }

    // MARK: Basics

    private var basics: some View {
        Section {
            TextField(text: $step.title, prompt: Text(verbatim: RoutineStep.builtInTitle(step.id) ?? step.kind.title)) {
                Text(verbatim: tr("Name", "Name"))
            }
            TextField(text: $step.note, prompt: Text(verbatim: tr("A short hint, e.g. how to do it", "Ein kurzer Hinweis, z. B. wie es geht")), axis: .vertical) {
                Text(verbatim: tr("Note", "Hinweis"))
            }
            .lineLimit(1...4)
            Picker(selection: $step.effect) {
                ForEach(RoutineEffect.allCases) { effect in
                    Text(verbatim: effect.title).tag(effect)
                }
            } label: {
                Text(verbatim: tr("What it’s for", "Wofür"))
            }
            DisclosureGroup {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: symbolCell), spacing: 8)], spacing: 8) {
                    ForEach(Self.symbols, id: \.self) { name in
                        Button {
                            step.symbol = name
                            Haptics.play(.selection)
                        } label: {
                            Image(systemName: name)
                                .font(.title3)
                                .frame(width: symbolCell, height: symbolCell)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(step.symbol == name ? Tone.actionFill.opacity(0.22) : Tone.subtleSurface))
                                // The chosen one also gets an outline – not only a colour.
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Tone.accentText, lineWidth: step.symbol == name ? 2 : 0))
                        }
                        .buttonStyle(.borderless)
                        // "figure core training", not "figure.core.training".
                        .accessibilityLabel(Text(verbatim: Self.spokenName(name)))
                        .accessibilityAddTraits(step.symbol == name ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            } label: {
                HStack {
                    Text(verbatim: tr("Symbol", "Symbol"))
                    Spacer()
                    Image(systemName: step.symbol).foregroundStyle(Tone.accentText)
                }
            }
        } header: {
            Label { Text(verbatim: step.kind.title) } icon: { Image(systemName: step.kind.symbol) }
        } footer: {
            Text(verbatim: step.kind.hint + " " + tr("“What it’s for” picks the research Maria shows you afterwards.", "„Wofür“ bestimmt, welche Forschung dir Maria danach zeigt."))
        }
    }

    static func spokenName(_ symbol: String) -> String {
        symbol.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " ")
    }

    // MARK: Timer & challenge

    private static let quickChoices = [30, 60, 90, 120, 180, 300]
    private static let cueChoices = [0, 15, 30, 60]

    private func cueTitle(_ seconds: Int) -> String {
        seconds == 0 ? tr("Off", "Aus") : tr("every \(seconds) s", "alle \(seconds) s")
    }

    private var targetStepper: some View {
        Stepper(value: $step.seconds, in: 15...3600, step: 15) {
            HStack {
                Text(verbatim: step.kind == .challenge ? tr("Goal", "Ziel") : tr("Duration", "Dauer"))
                Spacer()
                Text(verbatim: TimeCode.clock(Double(step.seconds)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var cuePicker: some View {
        Picker(selection: $step.cueEvery) {
            ForEach(Self.cueChoices, id: \.self) { s in
                Text(verbatim: cueTitle(s)).tag(s)
            }
        } label: {
            Text(verbatim: tr("Speak the time", "Zeit ansagen"))
        }
    }

    private var timerSection: some View {
        Section {
            targetStepper
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: tr("Quick choices before the start", "Schnellauswahl vor dem Start"))
                // One row – wrapped at large text sizes.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: chipWidth), spacing: 6)], spacing: 6) {
                    ForEach(Self.quickChoices, id: \.self) { s in
                        let isOn = step.quickSeconds.contains(s)
                        Button {
                            if isOn { step.quickSeconds.removeAll { $0 == s } } else { step.quickSeconds = (step.quickSeconds + [s]).sorted() }
                            Haptics.play(.selection)
                        } label: {
                            Text(verbatim: TimeCode.clock(Double(s)))
                                .font(.footnote.weight(.semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: chipHeight)
                                .background(Capsule().fill(isOn ? Tone.actionFill : Tone.subtleSurface))
                                .foregroundStyle(isOn ? Tone.actionForeground : Tone.onSubtle)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 2)
            cuePicker
            Toggle(isOn: $step.autoFinish) {
                Text(verbatim: tr("Done automatically at the end", "Am Ende automatisch erledigt"))
            }
            Toggle(isOn: $step.waterLock) {
                Text(verbatim: tr("Water lock on the Apple Watch", "Wassersperre auf der Watch"))
            }
        } header: {
            Text(verbatim: tr("Timer", "Timer"))
        } footer: {
            Text(verbatim: tr("The water lock keeps drops from tapping the watch – turn the crown to unlock.",
                              "Die Wassersperre schützt die Watch vor Tropfen – zum Entsperren die Krone drehen."))
        }
    }

    private var challengeSection: some View {
        Section {
            targetStepper
            cuePicker
        } header: {
            Text(verbatim: tr("Challenge", "Challenge"))
        } footer: {
            Text(verbatim: tr("The clock keeps running past the goal – you end it with “Done”. Your record is shown while you hold.",
                              "Die Uhr läuft über das Ziel hinaus weiter – du beendest mit „Erledigt“. Dein Rekord steht dabei."))
        }
    }

    // MARK: Breathing

    private var breathingSection: some View {
        Section {
            Stepper(value: $step.breathing.rounds, in: 1...6) {
                valueRow(tr("Rounds", "Runden"), "\(step.breathing.rounds)")
            }
            Stepper(value: $step.breathing.breaths, in: 10...60, step: 5) {
                valueRow(tr("Breaths per round", "Atemzüge pro Runde"), "\(step.breathing.breaths)")
            }
            Picker(selection: $step.breathing.secondsPerBreath) {
                ForEach(WimHofOptions.paces, id: \.self) { pace in
                    Text(verbatim: WimHofOptions.paceTitle(pace)).tag(pace)
                }
            } label: {
                Text(verbatim: tr("Pace", "Tempo"))
            }
            Toggle(isOn: $step.breathing.retention) {
                Text(verbatim: tr("Hold your breath after each round", "Nach jeder Runde Luft anhalten"))
            }
            Stepper(value: $step.breathing.recoveryHold, in: 10...30, step: 5) {
                valueRow(tr("Recovery breath, hold", "Erholungsatem halten"), "\(Int(step.breathing.recoveryHold)) s")
            }
        } header: {
            Text(verbatim: tr("Wim Hof breathing · ≈ \(TimeCode.minutes(step.estimatedSeconds))", "Wim-Hof-Atmung · ≈ \(TimeCode.minutes(step.estimatedSeconds))"))
        } footer: {
            Text(verbatim: tr("Only sitting or lying down – never in or near water, never while driving. If you feel dizzy, just breathe normally.",
                              "Nur im Sitzen oder Liegen – nie im oder am Wasser, nie beim Autofahren. Wird dir schwindlig, atme einfach normal weiter."))
        }
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(verbatim: title)
            Spacer()
            Text(verbatim: value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Prayer

    private var modeExplanation: String {
        switch step.prayer.mode {
        case .audio:
            return tr("Maria reads each part aloud. Parts you know by heart get a bell instead – then it’s your turn for their time.",
                      "Maria liest jeden Teil vor. Auswendig gelernte Teile bekommen stattdessen einen Klang – dann bist du für ihre Dauer dran.")
        case .text:
            return tr("You read it yourself; “Next” moves on. A soft bell when the position changes.",
                      "Du liest selbst; „Weiter“ geht zum nächsten Teil. Ein leiser Klang, wenn die Position wechselt.")
        case .sounds:
            return tr("No text, no voice: a bell starts each part and it lasts its set time.",
                      "Kein Text, keine Stimme: Ein Klang beginnt jeden Teil, er dauert die eingestellte Zeit.")
        }
    }

    /// The prayer of your list this step uses.
    private var linkedPrayer: Routine? {
        guard step.prayer.isLinked else { return nil }
        return RoutineStore.shared.prayers.first { $0.id == step.prayer.source }
    }

    @ViewBuilder
    private var prayerSections: some View {
        if !draft.routine.isPrayer {
            Section {
                Picker(selection: $step.prayer.source) {
                    Text(verbatim: tr("Own text", "Eigener Text")).tag("")
                    ForEach(RoutineStore.shared.prayers) { prayer in
                        Text(verbatim: prayer.displayTitle).tag(prayer.id)
                    }
                } label: {
                    Text(verbatim: tr("Text from", "Text aus"))
                }
                if let linked = linkedPrayer, let linkedStep = linked.prayerStep {
                    NavigationLink {
                        PrayerEditorView(id: linked.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: tr("Edit “\(linked.displayTitle)”", "„\(linked.displayTitle)“ bearbeiten"))
                            Text(verbatim: PrayerListView.summary(linkedStep))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(verbatim: tr("Prayer", "Gebet"))
            } footer: {
                Text(verbatim: linkedPrayer == nil
                     ? tr("Pick a prayer from your prayer list – what you learn by heart there counts here too.",
                          "Wähl ein Gebet aus deiner Gebetsliste – was du dort auswendig lernst, gilt auch hier.")
                     : tr("Text, mode and what you know by heart come from your prayer list.",
                          "Text, Modus und was du auswendig kannst, kommen aus deiner Gebetsliste."))
            }
        }
        if linkedPrayer == nil {
            ownPrayerSections
        }
    }

    @ViewBuilder
    private var ownPrayerSections: some View {
        Section {
            Picker(selection: $step.prayer.mode) {
                ForEach(PrayerMode.allCases) { mode in
                    Text(verbatim: mode.title).tag(mode)
                }
            } label: {
                Text(verbatim: tr("Mode", "Modus"))
            }
            .pickerStyle(.segmented)
        } header: {
            Text(verbatim: tr("Prayer", "Gebet"))
        } footer: {
            Text(verbatim: modeExplanation)
        }
        Section {
            if step.prayer.parts.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "text.book.closed")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: tr("No text yet", "Noch kein Text"))
                            .font(.headline)
                        Text(verbatim: tr("Paste your prayer – Maria splits it into parts. Until then the step is left out of the routine.",
                                          "Füg dein Gebet ein – Maria teilt es in Teile. Bis dahin wird der Schritt in der Routine ausgelassen."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            ForEach(step.prayer.parts) { part in
                partRow(part)
                    .contextMenu {
                        Button { duplicatePart(part) } label: {
                            Label { Text(verbatim: tr("Duplicate", "Duplizieren")) } icon: { Image(systemName: "plus.square.on.square") }
                        }
                        Button(role: .destructive) {
                            step.prayer.parts.removeAll { $0.id == part.id }
                        } label: {
                            Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
                        }
                    }
            }
            .onMove { step.prayer.parts.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { step.prayer.parts.remove(atOffsets: $0) }
            Button { showPaste = true } label: {
                Label { Text(verbatim: tr("Paste text", "Text einfügen")) } icon: { Image(systemName: "doc.on.clipboard") }
            }
            Button {
                let part = PrayerPart(posture: step.prayer.parts.last?.posture ?? "", seconds: 30)
                step.prayer.parts.append(part)
                openPart = part.id
            } label: {
                Label { Text(verbatim: tr("Add part", "Teil hinzufügen")) } icon: { Image(systemName: "plus") }
            }
        } header: {
            HStack {
                Text(verbatim: tr("Parts", "Teile"))
                Spacer()
                if !step.prayer.parts.isEmpty {
                    Text(verbatim: "≈ " + TimeCode.minutes(step.prayer.totalSeconds)).monospacedDigit()
                }
            }
        } footer: {
            Text(verbatim: tr("Mark the parts you know by heart – Maria then leaves them to you.", "Markier die Teile, die du auswendig kannst – die überlässt Maria dann dir."))
        }
    }

    private func partRow(_ part: PrayerPart) -> some View {
        HStack(spacing: 10) {
            Button { openPart = part.id } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: partTitle(part))
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                        .foregroundStyle(Color.primary)
                    HStack(spacing: 6) {
                        if !part.posture.isEmpty {
                            Label { Text(verbatim: part.posture) } icon: { Image(systemName: "figure.stand") }
                        }
                        if part.repeats > 1 {
                            Text(verbatim: "\(part.repeats)×").fontWeight(.semibold)
                        }
                        Text(verbatim: TimeCode.clock(part.seconds)).monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            Button {
                guard let i = step.prayer.parts.firstIndex(where: { $0.id == part.id }) else { return }
                // The same words come back in every cycle – learned once, learned everywhere.
                let spoken = !step.prayer.parts[i].spoken
                let words = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
                for j in step.prayer.parts.indices
                where j == i || (!words.isEmpty && step.prayer.parts[j].text.trimmingCharacters(in: .whitespacesAndNewlines) == words) {
                    step.prayer.parts[j].spoken = spoken
                }
                Haptics.play(.selection)
            } label: {
                Label { Text(verbatim: tr("By heart", "Auswendig")) } icon: {
                    Image(systemName: part.spoken ? "circle" : "checkmark.circle.fill")
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(part.spoken ? Tone.subtleSurface : Tone.actionFill.opacity(0.2)))
                .foregroundStyle(part.spoken ? Tone.textSecondary : Tone.accentText)
            }
            .buttonStyle(.borderless)
            .accessibilityAddTraits(part.spoken ? [] : .isSelected)
        }
    }

    /// The same part once more right after it – e.g. a verse said in every cycle.
    private func duplicatePart(_ part: PrayerPart) {
        guard let i = step.prayer.parts.firstIndex(where: { $0.id == part.id }) else { return }
        var copy = step.prayer.parts[i]
        copy.id = UUID().uuidString
        step.prayer.parts.insert(copy, at: i + 1)
        Haptics.play(.selection)
    }

    private func partTitle(_ part: PrayerPart) -> String {
        let title = part.title.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty { return title }
        let first = part.text.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? tr("Part", "Teil") : first
    }

    // MARK: Audio & affirmations

    @ViewBuilder
    private var audioSections: some View {
        Section {
            if step.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: tr("Nothing to play yet", "Noch nichts zum Abspielen"))
                            .font(.headline)
                        Text(verbatim: tr("Add recordings, write affirmations below or pick music. Until then the step is left out of the routine.",
                                          "Füge Aufnahmen hinzu, schreib unten Affirmationen oder wähl Musik. Bis dahin wird der Schritt in der Routine ausgelassen."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            ForEach(step.affirmations.files) { file in
                HStack {
                    Image(systemName: RoutineAudio.exists(file.id) ? "waveform" : "exclamationmark.triangle")
                        .foregroundStyle(RoutineAudio.exists(file.id) ? Tone.accentText : Tone.warningText)
                        .frame(width: 26)
                    Text(verbatim: file.title).lineLimit(1)
                    Spacer()
                    Text(verbatim: TimeCode.clock(file.seconds))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .onMove { step.affirmations.files.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { offsets in
                let names = offsets.map { step.affirmations.files[$0].id }
                step.affirmations.files.remove(atOffsets: offsets)
                draft.releaseFiles(names)
            }
            Button {
                importTarget = .recordings
                isImporting = true
            } label: {
                Label { Text(verbatim: tr("Add recordings", "Aufnahmen hinzufügen")) } icon: { Image(systemName: "plus") }
            }
        } header: {
            Text(verbatim: tr("Recordings", "Aufnahmen"))
        } footer: {
            Text(verbatim: tr("Audio files play in this order, e.g. your own incantations from Voice Memos (share → save to Files). They stay on this device.",
                              "Audiodateien laufen in dieser Reihenfolge, z. B. deine eigenen Incantations aus Sprachmemos (Teilen → In Dateien sichern). Sie bleiben auf diesem Gerät."))
        }
        Section {
            TextEditor(text: $step.affirmations.text)
                .frame(minHeight: 120)
                .overlay(alignment: .topLeading) {
                    if step.affirmations.text.isEmpty {
                        Text(verbatim: tr("I am calm and strong.\nToday I choose courage.", "Ich bin ruhig und stark.\nHeute wähle ich Mut."))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            Stepper(value: $step.affirmations.repeats, in: 1...10) {
                valueRow(tr("Repeats", "Wiederholungen"), "\(step.affirmations.repeats)×")
            }
            Stepper(value: $step.affirmations.gap, in: 0...15, step: 1) {
                valueRow(tr("Pause between lines", "Pause zwischen Sätzen"), "\(Int(step.affirmations.gap)) s")
            }
            VStack(alignment: .leading, spacing: 4) {
                valueRow(tr("Voice volume", "Lautstärke der Stimme"), "\(Int((step.affirmations.voiceVolume * 100).rounded())) %")
                Slider(value: $step.affirmations.voiceVolume, in: 0.2...1)
            }
        } header: {
            Text(verbatim: tr("Affirmations", "Affirmationen"))
        } footer: {
            Text(verbatim: tr("One line each – Maria speaks them after your recordings, over the music.",
                              "Ein Satz pro Zeile – Maria spricht sie nach deinen Aufnahmen, über der Musik."))
        }
    }

    // MARK: Music

    private var musicSection: some View {
        Section {
            Menu {
                Button { setMusic(.none) } label: {
                    Label { Text(verbatim: tr("No music", "Keine Musik")) } icon: { Image(systemName: "speaker.slash") }
                }
                Section {
                    ForEach(Soundscape.allCases.filter { $0 != .silence }) { scape in
                        Button {
                            setMusic(RoutineMusic(source: .soundscape, value: scape.rawValue, title: "", volume: currentVolume))
                        } label: {
                            Label { Text(verbatim: scape.title) } icon: { Image(systemName: scape.symbol) }
                        }
                    }
                } header: {
                    Text(verbatim: tr("Soundscapes", "Klangwelten"))
                }
                Section {
                    Button {
                        importTarget = .music
                        isImporting = true
                    } label: {
                        Label { Text(verbatim: tr("Own file …", "Eigene Datei …")) } icon: { Image(systemName: "folder") }
                    }
                    Button { showFreeMusic = true } label: {
                        Label { Text(verbatim: tr("Find free music …", "Freie Musik suchen …")) } icon: { Image(systemName: "magnifyingglass") }
                    }
                    #if os(iOS)
                    Button { showMusicApp = true } label: {
                        Label { Text(verbatim: tr("From the Music app …", "Aus der Musik-App …")) } icon: { Image(systemName: "music.note.list") }
                    }
                    #endif
                }
            } label: {
                HStack {
                    Text(verbatim: tr("Music", "Musik"))
                        .foregroundStyle(Color.primary)
                    Spacer()
                    Label { Text(verbatim: musicLabel) } icon: { Image(systemName: musicSymbol) }
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            if step.music.source == .file {
                if !step.music.title.isEmpty {
                    Text(verbatim: step.music.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if !RoutineAudio.exists(step.music.value) {
                    Label { Text(verbatim: tr("The file isn’t on this device – pick it again here.", "Die Datei ist nicht auf diesem Gerät – wähl sie hier noch einmal aus.")) } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.caption)
                    .foregroundStyle(Tone.warningText)
                }
            }
            if step.music.isOn && step.music.hasOwnVolume {
                VStack(alignment: .leading, spacing: 4) {
                    valueRow(tr("Volume", "Lautstärke"), "\(Int((step.music.volume * 100).rounded())) %")
                    Slider(value: $step.music.volume, in: 0.05...1)
                }
            }
        } header: {
            Text(verbatim: tr("Music", "Musik"))
        } footer: {
            Text(verbatim: step.music.source == .library
                 ? tr("Plays in the Music app on your iPhone at its volume and pauses when the step is done. Only music: the step lasts until you tap done.",
                      "Läuft in der Musik-App auf dem iPhone in ihrer Lautstärke und pausiert, wenn der Schritt fertig ist. Nur Musik: Der Schritt dauert, bis du auf Fertig tippst.")
                 : tr("Plays during the step and gets quieter while Maria speaks. Own and free music stay on this device.",
                      "Läuft während des Schritts und wird leiser, wenn Maria spricht. Eigene und freie Musik bleiben auf diesem Gerät."))
        }
    }

    private var currentVolume: Double { step.music.isOn ? step.music.volume : 0.5 }

    private var musicLabel: String {
        switch step.music.source {
        case .none: return tr("None", "Keine")
        case .soundscape: return step.music.displayTitle
        case .file:
            // Free music carries "Title – Creator · CC BY 4.0": show the title, the full credit is below.
            let title = step.music.title.components(separatedBy: " – ").first ?? step.music.title
            return title.isEmpty ? tr("Own file", "Eigene Datei") : title
        case .library: return step.music.displayTitle
        }
    }

    private var musicSymbol: String {
        switch step.music.source {
        case .none: return "speaker.slash"
        case .soundscape: return step.music.soundscape?.symbol ?? "waveform"
        case .file: return "music.note"
        case .library: return "music.note.list"
        }
    }

    private func setMusic(_ music: RoutineMusic) {
        let old = step.music
        step.music = music
        if old.source == .file, old.value != music.value || music.source != .file {
            draft.releaseFiles([old.value])
        }
    }

    // MARK: Import

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            let target = importTarget
            Task { @MainActor in
                var added: [RoutineAudioFile] = []
                for url in urls {
                    do {
                        let name = try RoutineAudio.importFile(from: url)
                        let title = url.deletingPathExtension().lastPathComponent
                        let seconds = await RoutineAudio.duration(of: RoutineAudio.url(name))
                        if target == .music {
                            setMusic(RoutineMusic(source: .file, value: name, title: title, volume: currentVolume))
                            break
                        }
                        added.append(RoutineAudioFile(id: name, title: title, seconds: seconds))
                    } catch {
                        importError = error.localizedDescription
                    }
                }
                if !added.isEmpty { step.affirmations.files += added }
            }
        }
    }
}

// MARK: - Prayer part

private struct PrayerPartEditor: View {
    @Binding var part: PrayerPart

    private static var postures: [String] {
        [tr("Standing", "Stehen"), tr("Bowing", "Verbeugung"), tr("Kneeling", "Knien"), tr("Prostration", "Niederwerfung"), tr("Sitting", "Sitzen")]
    }

    var body: some View {
        Form {
            Section {
                TextField(text: $part.title, prompt: Text(verbatim: tr("e.g. Opening", "z. B. Eröffnung"))) {
                    Text(verbatim: tr("Title", "Titel"))
                }
                HStack {
                    TextField(text: $part.posture, prompt: Text(verbatim: tr("e.g. Standing", "z. B. Stehen"))) {
                        Text(verbatim: tr("Position", "Position"))
                    }
                    Menu {
                        ForEach(Self.postures, id: \.self) { posture in
                            Button { part.posture = posture } label: { Text(verbatim: posture) }
                        }
                        Button { part.posture = "" } label: { Text(verbatim: tr("None", "Keine")) }
                    } label: {
                        Image(systemName: "figure.stand")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            } footer: {
                Text(verbatim: tr("The position is shown big while the part runs – a bell marks a change.",
                                  "Die Position steht groß da, solange der Teil läuft – ein Klang markiert den Wechsel."))
            }
            Section {
                Toggle(isOn: Binding(get: { !part.spoken }, set: { part.spoken = !$0 })) {
                    Text(verbatim: tr("Learned by heart", "Auswendig gelernt"))
                }
                Stepper(value: Binding(get: { part.repeats }, set: { part.repeats = max(1, $0) }), in: 1...10) {
                    HStack {
                        Text(verbatim: tr("Said", "Gesprochen"))
                        Spacer()
                        Text(verbatim: part.repeats == 1 ? tr("once", "einmal") : "\(part.repeats)×").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $part.seconds, in: 5...900, step: 5) {
                    HStack {
                        Text(verbatim: tr("Time", "Dauer"))
                        Spacer()
                        Text(verbatim: TimeCode.clock(part.seconds)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Button {
                    part.seconds = (PrayerText.estimatedSeconds(part.text, repeats: part.repeats) / 5).rounded() * 5
                } label: {
                    Label { Text(verbatim: tr("Estimate from the text", "Aus dem Text schätzen")) } icon: { Image(systemName: "wand.and.stars") }
                }
            } footer: {
                Text(verbatim: tr("Parts learned by heart aren’t read aloud: Maria shows the text and gives you this time.",
                                  "Auswendig gelernte Teile liest Maria nicht vor: Sie zeigt den Text und lässt dir diese Zeit."))
            }
            Section {
                TextEditor(text: $part.text)
                    .frame(minHeight: 200)
            } header: {
                Text(verbatim: tr("Text", "Text"))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Text(verbatim: part.title.isEmpty ? tr("Part", "Teil") : part.title))
        .inlineNavigationTitle()
    }
}

// MARK: - Paste

/// Pasting a prayer's text – pushed inside the step editor's navigation (Back cancels).
private struct PrayerPasteView: View {
    let hasParts: Bool
    /// Several prayers ("== Name ==") go to the prayer list instead.
    var onImportList: (([PrayerImport]) -> Void)?
    let onAdd: ([PrayerPart], _ replace: Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        // Read once per change – a long pasted text was parsed several times on every key press.
        let parts = PrayerText.parts(from: text)
        let prayers = PrayerText.prayers(from: text)
        let isList = prayers.count > 1 && onImportList != nil
        Form {
            PrayerTextInput(text: $text)
            if prayers.count > 1, let onImportList {
                Section {
                    ForEach(Array(prayers.enumerated()), id: \.offset) { _, prayer in
                        PrayerImportRow(prayer: prayer)
                    }
                    Button {
                        onImportList(prayers)
                        dismiss()
                    } label: {
                        Label { Text(verbatim: tr("Add \(prayers.count) prayers to your list", "\(prayers.count) Gebete in deine Liste übernehmen")) } icon: {
                            Image(systemName: "square.and.arrow.down")
                        }
                    }
                } header: {
                    Text(verbatim: tr("\(prayers.count) prayers", "\(prayers.count) Gebete"))
                } footer: {
                    Text(verbatim: tr("This step then uses the first one. Each prayer can also be started on its own.",
                                      "Dieser Schritt nutzt dann das erste. Jedes Gebet kannst du auch einzeln starten."))
                }
            } else if !parts.isEmpty {
                Section {
                    ForEach(parts) { part in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: part.title.isEmpty ? (part.text.components(separatedBy: .newlines).first ?? "") : part.title)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text(verbatim: [part.posture, TimeCode.clock(part.seconds)].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(verbatim: parts.count == 1 ? tr("1 part", "1 Teil") : tr("\(parts.count) parts", "\(parts.count) Teile"))
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Text(verbatim: tr("Paste text", "Text einfügen")))
        .inlineNavigationTitle()
        .toolbar {
            if hasParts {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { add(parts, replace: false) } label: { Text(verbatim: tr("Add to the parts", "An die Teile anhängen")) }
                        Button(role: .destructive) { add(parts, replace: true) } label: { Text(verbatim: tr("Replace all parts", "Alle Teile ersetzen")) }
                    } label: {
                        Text(verbatim: tr("Add", "Übernehmen"))
                    }
                    .disabled(parts.isEmpty || isList)
                }
            } else {
                ToolbarItem(placement: .confirmationAction) {
                    Button { add(parts, replace: true) } label: { Text(verbatim: tr("Add", "Übernehmen")) }
                        .disabled(parts.isEmpty || isList)
                }
            }
        }
    }

    private func add(_ parts: [PrayerPart], replace: Bool) {
        onAdd(parts, replace)
        dismiss()
    }
}
