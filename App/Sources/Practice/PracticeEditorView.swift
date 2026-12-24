import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

/// Create or edit any practice: guided session, breathing, break protocol, prayer …
struct PracticeEditorView: View {
    let practice: Practice?
    let initialKind: PracticeKind

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \PracticeCollection.sortIndex) private var collections: [PracticeCollection]

    @State private var spec: PracticeSpec
    @State private var tagsText: String
    @State private var selectedCollections: Set<String>
    @State private var editingSegment: Segment?
    @State private var targetMinutes: Double
    @State private var newCueTimeText = "1:00"
    @State private var newCueText = ""
    /// What the editor opened with – to tell whether Cancel would throw work away.
    @State private var original: PracticeSpec
    @State private var originalTags: String
    @State private var originalCollections: Set<String>
    @State private var confirmDiscard = false
    /// A save is under way or done – a second tap on Save must not save (or insert) twice.
    @State private var isSaving = false
    /// The last save didn't reach the store: the sheet stays open with the entry and offers to try again.
    @State private var saveFailed = false
    /// Whether the failed save was "Save & play" – trying again does the same.
    @State private var retryPlays = false
    /// The new practice once it is in the context – a second attempt reuses it instead of inserting another.
    @State private var draft: Practice?
    /// What the practice looked like before the first attempt wrote to it, so Discard after a failed save
    /// really leaves it as it was.
    @State private var undo: SaveUndo?

    private struct SaveUndo {
        let spec: PracticeSpec
        let priority: Int
        let userEdited: Bool
        let collections: [PracticeCollection]?
    }

    init(practice: Practice?, initialKind: PracticeKind) {
        self.practice = practice
        self.initialKind = initialKind
        let base = practice?.spec ?? PracticeEditorView.template(for: initialKind)
        let tags = base.tags.joined(separator: ", ")
        let collections = Set(practice?.collectionList.map(\.name) ?? [])
        _spec = State(initialValue: base)
        _tagsText = State(initialValue: tags)
        _selectedCollections = State(initialValue: collections)
        _targetMinutes = State(initialValue: max(1, (base.duration / 60).rounded()))
        _original = State(initialValue: base)
        _originalTags = State(initialValue: tags)
        _originalCollections = State(initialValue: collections)
    }

    private var hasChanges: Bool {
        spec != original || tagsText != originalTags || selectedCollections != originalCollections
            || !newCueText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func template(for kind: PracticeKind) -> PracticeSpec {
        let id = "custom-\(UUID().uuidString.prefix(8).lowercased())"
        switch kind {
        case .breakProtocol:
            return PracticeSpec(id: id, title: String(localized: "New Break"), subtitle: "", kind: .breakProtocol, segments: [
                Segment(kind: .speak, title: String(localized: "Arrive"), duration: 30, text: String(localized: "Stop. Phone face down. [pause 2s] Let the shoulders drop."), bell: BellPlan(atStart: true)),
                Segment(kind: .rest, title: String(localized: "Rest"), duration: 180, text: String(localized: "Nothing to do. Let thoughts come and go.")),
                Segment(kind: .activity, title: String(localized: "Move"), duration: 300, text: String(localized: "Time to move. Go straight into it."), bell: BellPlan(atStart: true)),
            ])
        case .breathing:
            return PracticeSpec(id: id, title: String(localized: "New Breathing"), kind: .breathing, segments: [
                Segment(kind: .speak, title: String(localized: "Arrive"), duration: 15, text: String(localized: "Sit tall and soft. Follow the circle.")),
                Segment(kind: .breathe, title: String(localized: "Breathe"), duration: 240, breath: .coherent),
                Segment(kind: .rest, title: String(localized: "Settle"), duration: 15, text: String(localized: "Let the breath return to its own rhythm.")),
            ])
        case .prayer:
            return PracticeSpec(id: id, title: String(localized: "New Prayer"), kind: .prayer, segments: [
                Segment(kind: .speak, title: String(localized: "Be still"), duration: 30, text: String(localized: "Let's be still for a moment.")),
                Segment(kind: .prayer, title: String(localized: "Prayer"), duration: 90, text: ""),
                Segment(kind: .rest, title: String(localized: "Silence"), duration: 60),
            ])
        case .timer:
            return PracticeSpec(id: id, title: String(localized: "Silent Timer"), kind: .timer, segments: [
                Segment(kind: .timer, title: String(localized: "Sit"), duration: 600, bell: BellPlan(atStart: true)),
            ])
        default:
            return PracticeSpec(id: id, title: String(localized: "New Session"), kind: kind, segments: [
                Segment(kind: .speak, title: String(localized: "Arrive"), duration: 60, text: String(localized: "Find a comfortable position and close your eyes.")),
                Segment(kind: .rest, title: String(localized: "Rest"), duration: 240),
                Segment(kind: .speak, title: String(localized: "Return"), duration: 60, text: String(localized: "Slowly come back. Open your eyes when you're ready.")),
            ])
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $spec.title)
                        .font(.headline)
                    TextField("Subtitle (e.g. “8 min · after work”)", text: $spec.subtitle)
                    TextField("Description", text: $spec.summary, axis: .vertical)
                        .lineLimit(2...6)
                    Picker("Kind", selection: $spec.kind) {
                        // Routines are built in the routine editor, not as a practice.
                        ForEach(PracticeKind.allCases.filter { $0 != .routine }) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                }

                Section("Look") {
                    PaletteSwatchPicker(palette: $spec.palette)
                    DisclosureGroup {
                        SymbolPicker(symbol: $spec.symbol)
                    } label: {
                        Label("Symbol", systemImage: spec.symbol)
                    }
                }

                Section("Sound & voice") {
                    Picker("Voice style", selection: $spec.style) {
                        ForEach(VoiceStyle.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    Picker("Voice", selection: $spec.voice) {
                        Text("Default").tag("")
                        Text(app.voice.displayName(for: .primary)).tag("male")
                        Text(app.voice.displayName(for: .alternate)).tag("female")
                        Text("Apple voice").tag("apple")
                        if !["", "male", "female", "apple"].contains(spec.voice) {
                            Text("Custom ID \(spec.voice.prefix(6))…").tag(spec.voice)
                        }
                    }
                    Picker("Background", selection: $spec.soundscape) {
                        ForEach(Soundscape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                }

                Section {
                    ForEach(Array(spec.segments.enumerated()), id: \.element.id) { index, segment in
                        Button {
                            editingSegment = segment
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: segment.kind.symbol)
                                    .frame(width: 24)
                                    .foregroundStyle(spec.palette.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(segment.title.isEmpty ? segment.kind.title : segment.title)
                                        .foregroundStyle(.primary)
                                    Text(segment.text.isEmpty ? segment.kind.title : SpeechScript.plainText(segment.text))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("\(TimeCode.clock(spec.segmentStarts[index])) · \(TimeCode.short(segment.duration))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu { segmentActions(segment.id) }
                    }
                    .onMove { spec.segments.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { spec.segments.remove(atOffsets: $0) }
                    Menu {
                        ForEach(SegmentKind.allCases) { kind in
                            Button { addSegment(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                        }
                    } label: {
                        Label("Add segment", systemImage: "plus.circle.fill")
                    }
                } header: {
                    HStack {
                        Text("Timeline")
                        Spacer()
                        Text(TimeCode.short(spec.duration)).monospacedDigit()
                    }
                } footer: {
                    Text("Segments play one after another. Spoken text starts the segment; the rest is quiet. Use [pause 2s] for pauses.")
                }

                Section("Length") {
                    TimelineBar(segments: spec.segments, palette: spec.palette, height: 10)
                    Stepper(value: $targetMinutes, in: 1...180, step: 1) {
                        Text("Fit to \(Int(targetMinutes)) min").monospacedDigit()
                    }
                    Button("Scale all segments to \(Int(targetMinutes)) min") {
                        spec = spec.scaled(to: targetMinutes * 60)
                    }
                    .disabled(abs(spec.duration - targetMinutes * 60) < 1)
                }

                Section {
                    ForEach(spec.cues) { cue in
                        HStack(alignment: .firstTextBaseline) {
                            Text(TimeCode.clock(cue.at)).monospacedDigit().foregroundStyle(.secondary)
                            Text(cue.text)
                        }
                    }
                    .onDelete { spec.cues.remove(atOffsets: $0) }
                    HStack {
                        TextField("m:ss", text: $newCueTimeText)
                            .frame(width: 70)
                            .monospacedDigit()
                            #if os(iOS)
                            .keyboardType(.numbersAndPunctuation)
                            #endif
                            .foregroundStyle(TimeCode.parse(newCueTimeText) == nil ? Tone.warningText : Tone.textPrimary)
                        TextField("Reminder to speak", text: $newCueText)
                        Button {
                            // An unreadable time no longer silently becomes 1:00 – the button waits for a valid one.
                            guard let at = TimeCode.parse(newCueTimeText) else { return }
                            spec.cues.append(Cue(at: at, text: newCueText))
                            spec.cues.sort { $0.at < $1.at }
                            newCueText = ""
                        } label: { Image(systemName: "plus.circle.fill") }
                            .disabled(newCueText.trimmingCharacters(in: .whitespaces).isEmpty || TimeCode.parse(newCueTimeText) == nil)
                            .accessibilityLabel(Text(verbatim: tr("Add cue", "Hinweis hinzufügen")))
                    }
                } header: {
                    Text("Cues")
                } footer: {
                    Text("Extra spoken lines at an exact time, e.g. “Watch the river – don’t swim in it.” at 1:45.")
                }

                Section("Organize") {
                    TextField("Tags (comma separated)", text: $tagsText)
                    Picker("Priority", selection: $spec.priority) {
                        Text("None").tag(0)
                        Text("Low").tag(1)
                        Text("Medium").tag(2)
                        Text("High").tag(3)
                    }
                    if collections.contains(where: { !$0.isHidden }) {
                        ForEach(collections.filter { !$0.isHidden }) { collection in
                            Toggle(isOn: Binding(
                                get: { selectedCollections.contains(collection.name) },
                                set: { on in if on { selectedCollections.insert(collection.name) } else { selectedCollections.remove(collection.name) } }
                            )) {
                                Label(collection.name, systemImage: collection.symbol)
                            }
                        }
                    }
                }

                if !spec.notes.isEmpty {
                    Section("Field notes") {
                        ForEach($spec.notes) { $note in
                            VStack(alignment: .leading) {
                                TextField("Title", text: $note.title).font(.headline)
                                TextField("Text", text: $note.text, axis: .vertical).lineLimit(2...8)
                            }
                        }
                        .onDelete { spec.notes.remove(atOffsets: $0) }
                    }
                }

                EditorWarnings(spec: spec)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .safeAreaInset(edge: .bottom) {
                if saveFailed { saveFailedNote }
            }
            .navigationTitle(practice == nil ? "New \(spec.kind.title)" : "Edit")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges || saveFailed { confirmDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { save(thenPlay: true) } label: { Label("Save & play", systemImage: "play") }
                        .disabled(!canSave)
                }
            }
            .sheet(item: $editingSegment) { segment in
                SegmentEditorView(segment: segment, practiceStyle: spec.style) { updated in
                    if let i = spec.segments.firstIndex(where: { $0.id == updated.id }) {
                        spec.segments[i] = updated
                    }
                } onDelete: {
                    spec.segments.removeAll { $0.id == segment.id }
                }
            }
            // A swipe down must not silently throw away an edited practice (or one whose save failed).
            .interactiveDismissDisabled(hasChanges || saveFailed || isSaving)
            .confirmationDialog(tr("Discard your changes?", "Änderungen verwerfen?"), isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(tr("Discard changes", "Änderungen verwerfen"), role: .destructive) {
                    undoFailedSave()
                    dismiss()
                }
                Button(tr("Keep editing", "Weiter bearbeiten"), role: .cancel) {}
            }
        }
    }

    private var canSave: Bool {
        !isSaving && !spec.title.trimmingCharacters(in: .whitespaces).isEmpty && !spec.segments.isEmpty
    }

    /// Shown under the form when the store refused the save: what happened, that nothing is lost, and the retry.
    private var saveFailedNote: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            Label {
                Text(verbatim: tr("Saving didn't work. Your entry is still here.", "Das Speichern hat nicht geklappt. Deine Eingabe ist noch da."))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tone.errorText)
            }
            Button {
                save(thenPlay: retryPlays)
            } label: {
                Text(verbatim: tr("Save again", "Erneut speichern"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .disabled(!canSave)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
        .padding(.horizontal, Gap.page)
        .padding(.bottom, Gap.xs)
        .transition(.opacity)
    }

    private var currentSpec: PracticeSpec {
        var s = spec
        s.tags = tagsText.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        s.collections = Array(selectedCollections)
        return s
    }

    /// Long-press actions on a segment. Found by id at the moment of the tap, so an index can't go stale.
    @ViewBuilder
    private func segmentActions(_ id: UUID) -> some View {
        let index = spec.segments.firstIndex(where: { $0.id == id })
        Button {
            guard let i = spec.segments.firstIndex(where: { $0.id == id }) else { return }
            var copy = spec.segments[i]
            copy.id = UUID()
            spec.segments.insert(copy, at: i + 1)
        } label: {
            Label { Text(verbatim: tr("Duplicate", "Duplizieren")) } icon: { Image(systemName: "plus.square.on.square") }
        }
        if let index, index > 0 {
            Button {
                guard let i = spec.segments.firstIndex(where: { $0.id == id }), i > 0 else { return }
                spec.segments.swapAt(i, i - 1)
            } label: {
                Label { Text(verbatim: tr("Move up", "Nach oben")) } icon: { Image(systemName: "arrow.up") }
            }
        }
        if let index, index < spec.segments.count - 1 {
            Button {
                guard let i = spec.segments.firstIndex(where: { $0.id == id }), i < spec.segments.count - 1 else { return }
                spec.segments.swapAt(i, i + 1)
            } label: {
                Label { Text(verbatim: tr("Move down", "Nach unten")) } icon: { Image(systemName: "arrow.down") }
            }
        }
        Button(role: .destructive) {
            spec.segments.removeAll { $0.id == id }
        } label: {
            Label { Text(verbatim: tr("Delete", "Löschen")) } icon: { Image(systemName: "trash") }
        }
    }

    /// Discard after a failed save: take back what that attempt wrote into the context (nothing reached the store).
    private func undoFailedSave() {
        if let draft {
            context.delete(draft)
            self.draft = nil
        }
        if let practice, let undo {
            practice.apply(undo.spec)
            practice.priority = undo.priority
            practice.userEdited = undo.userEdited
            practice.collections = undo.collections
            self.undo = nil
        }
    }

    private func addSegment(_ kind: SegmentKind) {
        var segment = Segment(kind: kind, title: kind.title, duration: kind == .activity ? 300 : 60)
        if kind == .breathe { segment.breath = .coherent }
        if kind == .timer { segment.bell = BellPlan(atStart: true) }
        spec.segments.append(segment)
        editingSegment = segment
    }

    private func save(thenPlay: Bool = false) {
        // One save at a time; after a successful one the sheet is on its way out.
        guard !isSaving else { return }
        isSaving = true
        let final = currentSpec
        let target: Practice
        if let practice {
            if undo == nil {
                undo = SaveUndo(spec: practice.spec, priority: practice.priority, userEdited: practice.userEdited, collections: practice.collections)
            }
            practice.apply(final)
            practice.priority = final.priority
            practice.userEdited = true
            target = practice
        } else if let draft {
            // A failed attempt already inserted it: update that one.
            draft.apply(final)
            draft.priority = final.priority
            target = draft
        } else {
            target = Practice(spec: final, source: .custom)
            context.insert(target)
            draft = target
        }
        let hidden = (target.collections ?? []).filter(\.isHidden)
        target.collections = collections.filter { !$0.isHidden && selectedCollections.contains($0.name) } + hidden
        do {
            try context.save()
        } catch {
            // Keep the sheet and everything typed; say so in words and offer the retry.
            retryPlays = thenPlay
            withAnimation(Pace.ui) { saveFailed = true }
            isSaving = false
            AccessibilityNotification.Announcement(tr("Saving didn't work. Your entry is still here.", "Das Speichern hat nicht geklappt. Deine Eingabe ist noch da.")).post()
            return
        }
        saveFailed = false
        app.show(practice == nil ? String(localized: "Created “\(final.title)”") : String(localized: "Saved"))
        dismiss()
        if thenPlay {
            // The player is a full-screen cover; it can only appear once this sheet is gone.
            let appModel = app
            let ctx = context
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                appModel.play(target, context: ctx)
            }
        }
    }
}

struct SegmentEditorView: View {
    @State var segment: Segment
    let practiceStyle: VoiceStyle
    let onSave: (Segment) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var breathText: String = ""
    @State private var intervalSeconds: Int = 0
    /// The segment as it came in – a swipe down must not lose edits.
    private let original: Segment

    init(segment: Segment, practiceStyle: VoiceStyle, onSave: @escaping (Segment) -> Void, onDelete: @escaping () -> Void) {
        _segment = State(initialValue: segment)
        self.practiceStyle = practiceStyle
        self.onSave = onSave
        self.onDelete = onDelete
        self.original = segment
        _breathText = State(initialValue: segment.breath?.notation ?? "")
        _intervalSeconds = State(initialValue: Int((segment.bell.interval ?? 0).rounded()))
    }

    /// The usual intervals, plus the segment's own one if it is different (e.g. every 30 s or 4 min from an import) –
    /// otherwise the picker showed "None" while the bell kept ringing.
    private var intervalChoices: [Int] {
        var choices = [60, 120, 180, 300, 600, 900]
        let own = Int((original.bell.interval ?? 0).rounded())
        if own > 0 && !choices.contains(own) {
            choices.append(own)
            choices.sort()
        }
        return choices
    }

    private var spokenEstimate: TimeInterval {
        SpeechScript.estimatedDuration(segment.text, style: segment.style ?? practiceStyle)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $segment.kind) {
                        ForEach(SegmentKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    .onChange(of: segment.kind) { _, kind in
                        // A new breathing segment starts with a rhythm instead of an empty pattern field.
                        if kind == .breathe && segment.breath == nil {
                            segment.breath = .coherent
                            breathText = BreathPattern.coherent.notation
                        }
                    }
                    TextField("Title", text: $segment.title)
                    DurationPicker(seconds: $segment.duration)
                }
                Section {
                    TextField("Spoken at the start", text: $segment.text, axis: .vertical)
                        .lineLimit(3...12)
                    HStack {
                        Button("Insert [pause 2s]") { segment.text += segment.text.isEmpty ? "[pause 2s]" : " [pause 2s] " }
                            .font(.caption)
                        Spacer()
                        Text("≈ \(Int(spokenEstimate.rounded())) s spoken")
                            .font(.caption)
                            .foregroundStyle(spokenEstimate > segment.duration ? Tone.warningText : Tone.textSecondary)
                    }
                    TextField("On-screen caption (not spoken)", text: $segment.caption, axis: .vertical)
                        .lineLimit(1...4)
                    Picker("Voice style", selection: $segment.style) {
                        Text("Practice default (\(practiceStyle.title))").tag(VoiceStyle?.none)
                        ForEach(VoiceStyle.allCases) { Text($0.title).tag(VoiceStyle?.some($0)) }
                    }
                } header: {
                    Text("Voice")
                }
                if segment.kind == .breathe {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(BreathPattern.presets) { preset in
                                    Button(preset.name) {
                                        segment.breath = preset.pattern
                                        breathText = preset.pattern.notation
                                    }
                                    .buttonStyle(.secondaryAction)
                                }
                            }
                        }
                        TextField("Pattern in-hold-out-hold, e.g. 4-7-8", text: $breathText)
                            .onChange(of: breathText) { _, value in
                                if let p = BreathPattern(string: value) { segment.breath = p }
                            }
                        if let breath = segment.breath {
                            Text("\(breath.summary) · \(String(format: "%.1f", breath.breathsPerMinute)) breaths/min · \(breath.cycles(in: segment.duration)) cycles")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } header: { Text("Breathing pattern") }
                }
                Section("Bells") {
                    Toggle("Bell at the start", isOn: $segment.bell.atStart)
                    Toggle("Bell at the end", isOn: $segment.bell.atEnd)
                    Picker("Interval bell", selection: $intervalSeconds) {
                        Text("None").tag(0)
                        ForEach(intervalChoices, id: \.self) { seconds in
                            if seconds % 60 == 0 {
                                Text("Every \(seconds / 60) min").tag(seconds)
                            } else {
                                Text(verbatim: tr("Every \(TimeCode.clock(Double(seconds)))", "Alle \(TimeCode.clock(Double(seconds)))")).tag(seconds)
                            }
                        }
                    }
                    .onChange(of: intervalSeconds) { _, value in
                        segment.bell.interval = value > 0 ? TimeInterval(value) : nil
                    }
                }
                Section {
                    Button("Delete segment", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle(segment.title.isEmpty ? String(localized: "Segment") : segment.title)
            .inlineNavigationTitle()
            .interactiveDismissDisabled(segment != original)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(segment)
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }
}

struct CollectionEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query private var collections: [PracticeCollection]
    @State private var name = ""
    @State private var symbol = "square.stack"
    @State private var palette: Palette = .dusk

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                PaletteSwatchPicker(palette: $palette)
                Section("Symbol") { SymbolPicker(symbol: $symbol) }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle("New Collection")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        if let hidden = collections.first(where: { $0.isHidden && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                            hidden.sortIndex = collections.count
                            hidden.symbol = symbol
                            hidden.palette = palette
                        } else {
                            context.insert(PracticeCollection(name: trimmed, symbol: symbol, palette: palette, sortIndex: collections.count))
                        }
                        try? context.save()
                        app.show(String(localized: "Collection “\(name)” created"))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// The validator's notes on the draft – checked once per change, not once per use.
private struct EditorWarnings: View {
    let spec: PracticeSpec

    var body: some View {
        let warnings = PracticeValidator.warnings(for: spec)
        if !warnings.isEmpty {
            Section("Check") {
                ForEach(warnings, id: \.message) { w in
                    Label(w.message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Tone.warningText)
                }
            }
        }
    }
}
