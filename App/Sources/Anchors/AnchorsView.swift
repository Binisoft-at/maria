import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

/// "How are you right now?" – situations with the practices that help.
struct AnchorsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \Situation.sortIndex) private var situations: [Situation]
    /// An anchor of your own waiting for the delete confirmation (built-in ones are only hidden).
    @State private var situationToDelete: Situation?
    /// Pushed inside the Library (iPhone): the Library's stack already knows where practices and anchors go.
    var embedded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Anchors").eyebrowStyle().foregroundStyle(Tone.textSecondary)
                    Text("How are you\nright now?")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Tone.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: tr("Pick what’s going on. Maria suggests what may fit – calm or motivating, in the voice you like.",
                                      "Wähl, was gerade los ist. Maria schlägt vor, was passen könnte – ruhig oder motivierend, in der Stimme, die du magst."))
                        .font(.body)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
                CheckInCard()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 14)], spacing: 14) {
                    ForEach(situations.filter { !$0.isHidden }) { situation in
                        NavigationLink(value: situation) {
                            SituationCard(situation: situation)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if let first = situation.practiceList.first {
                                Button { play(first, in: situation, style: .calm) } label: { Label { Text(verbatim: tr("Start · calm", "Starten · ruhig")) } icon: { Image(systemName: "water.waves") } }
                                Button { play(first, in: situation, style: .motivational) } label: { Label { Text(verbatim: tr("Start · motivating", "Starten · motivierend")) } icon: { Image(systemName: "bolt.heart") } }
                            }
                            Button { app.sheet = .editSituation(situation) } label: { Label("Edit", systemImage: "pencil") }
                            Button(role: .destructive) {
                                if situation.sourceRaw == PracticeSource.builtIn.rawValue {
                                    LibraryService.remove(situation, in: context)
                                } else {
                                    situationToDelete = situation
                                }
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                    Button { app.sheet = .newSituation } label: {
                        VStack(spacing: 10) {
                            Image(systemName: "plus").font(.title2.weight(.light))
                            Text("New anchor").font(.headline)
                        }
                        .foregroundStyle(Tone.accentText)
                        .frame(maxWidth: .infinity, minHeight: 200)
                        .background(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Tone.surface))
                        .overlay {
                            RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
                                .strokeBorder(Tone.controlBorder, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        }
                        .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                    }
                    .buttonStyle(PressableCardStyle())
                }
                generateCard
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollRevealedTitle(String(localized: "Anchors"), after: 150)
        .pageBackground()
        .navigationTitle("Anchors")
        .inlineNavigationTitle()
        .modifier(AnchorDestinations(isOn: !embedded))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .newSituation } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New anchor")
            }
        }
        .confirmationDialog(
            Text(verbatim: tr("Delete “\(situationToDelete?.title ?? "")”?", "„\(situationToDelete?.title ?? "")“ löschen?")),
            isPresented: Binding(get: { situationToDelete != nil }, set: { if !$0 { situationToDelete = nil } }),
            titleVisibility: .visible,
            presenting: situationToDelete
        ) { situation in
            Button(tr("Delete", "Löschen"), role: .destructive) {
                situationToDelete = nil
                LibraryService.remove(situation, in: context)
            }
        } message: { _ in
            Text(verbatim: tr("The anchor disappears from all your devices. Its practices stay in your library.",
                              "Der Anker verschwindet von all deinen Geräten. Seine Übungen bleiben in deiner Bibliothek."))
        }
    }

    private var generateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Let an AI write anchors for your situations", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(Tone.textPrimary)
            Text("List what tends to throw you off. Maria builds a prompt; your AI answers with a CSV containing a calm and a motivational version for each situation.")
                .font(.subheadline)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { app.sheet = .aiPrompt(.situations) } label: {
                Label("Create with AI", systemImage: "wand.and.stars")
            }
            .buttonStyle(.secondaryAction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private func play(_ practice: Practice, in situation: Situation, style: VoiceStyle?) {
        situation.useCount += 1
        situation.lastUsedAt = Date()
        app.play(practice, context: context, style: style, contextTitle: situation.title)
    }
}

/// Where anchors and practices go – declared once per navigation stack.
private struct AnchorDestinations: ViewModifier {
    let isOn: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn {
            content
                .navigationDestination(for: Situation.self) { SituationDetailView(situation: $0) }
                .navigationDestination(for: Practice.self) { PracticeDetailView(practice: $0) }
        } else {
            content
        }
    }
}

struct SituationCard: View {
    let situation: Situation

    var body: some View {
        let count = situation.practiceList.count
        VStack(alignment: .leading, spacing: 6) {
            Text(situation.title)
                .font(.headline.weight(.semibold))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .minimumScaleFactor(0.85)
            Text(count == 1 ? "1 practice" : "\(count) practices")
                .font(.caption.weight(.medium))
                .opacity(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .padding(.top, 46)
        .frame(minHeight: 200, alignment: .bottomLeading)
        .overlay(alignment: .topLeading) {
            Image(systemName: situation.symbol)
                .font(.body.weight(.medium))
                .frame(width: 38, height: 38)
                .glassEffect(.clear, in: .circle)
                .padding(16)
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .background {
            ZStack {
                PracticeArt(seed: situation.artSeed, palette: situation.palette, motif: .waves)
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
                .fill(situation.palette.bottom)
                .shadow(color: situation.palette.top.opacity(0.22), radius: 12, y: 7)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SituationDetailView: View {
    @Bindable var situation: Situation
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var style: VoiceStyle?

    var body: some View {
        let palette = situation.palette
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ZStack(alignment: .bottomLeading) {
                    PracticeArt(seed: situation.artSeed, palette: palette, motif: .waves)
                    LinearGradient(colors: [.black.opacity(0), .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: situation.symbol)
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .glassEffect(.clear, in: .circle)
                        Text(situation.title)
                            .font(.title.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        if !situation.detail.isEmpty {
                            Text(situation.detail)
                                .font(.headline)
                                .opacity(0.88)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(24)
                }
                .frame(minHeight: 280)
                .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))

                VStack(alignment: .leading, spacing: 10) {
                    Text("Tone").font(.headline).foregroundStyle(Tone.textPrimary)
                    Picker("Tone", selection: $style) {
                        Text("As written").tag(VoiceStyle?.none)
                        Text("Calm").tag(VoiceStyle?.some(.calm))
                        Text("Meditative").tag(VoiceStyle?.some(.meditative))
                        Text("Motivational").tag(VoiceStyle?.some(.motivational))
                    }
                    .pickerStyle(.segmented)
                }

                SectionHeader(title: tr("What may help", "Was helfen kann"), subtitle: String(localized: "Shortest first"))
                ForEach(situation.practiceList) { practice in
                    HStack {
                        NavigationLink(value: practice) {
                            PracticeRow(practice: practice)
                        }
                        .buttonStyle(.plain)
                        Button {
                            situation.useCount += 1
                            situation.lastUsedAt = Date()
                            app.play(practice, context: context, style: style ?? situation.style, contextTitle: situation.title)
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Tone.actionForeground)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Tone.actionFill))
                                .contentShape(Circle())
                        }
                        .accessibilityLabel(Text(verbatim: tr("Start \(practice.title)", "\(practice.title) starten")))
                        .buttonStyle(.plain)
                    }
                    .surfaceCard(padding: Gap.s)
                }
                if situation.practiceList.isEmpty {
                    BuddyEmptyState(title: tr("No practices linked", "Keine Übungen verknüpft"),
                                    message: tr("Edit this anchor to link practices.", "Bearbeite diesen Anker, um Übungen zu verknüpfen."),
                                    pose: .explaining) {
                        Button(String(localized: "Edit")) { app.sheet = .editSituation(situation) }
                            .buttonStyle(.primaryAction)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .pageBackground()
        .navigationTitle(situation.title)
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { app.sheet = .editSituation(situation) }
            }
        }
    }
}

struct SituationEditorView: View {
    let situation: Situation?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<Practice> { !$0.isArchived }, sort: \Practice.title) private var practices: [Practice]
    @Query private var situations: [Situation]

    @State private var title: String
    @State private var detail: String
    @State private var symbol: String
    @State private var palette: Palette
    @State private var style: VoiceStyle?
    @State private var linked: Set<UUID>
    @State private var practiceSearch = ""

    init(situation: Situation?) {
        self.situation = situation
        _title = State(initialValue: situation?.title ?? "")
        _detail = State(initialValue: situation?.detail ?? "")
        _symbol = State(initialValue: situation?.symbol ?? "lifepreserver")
        _palette = State(initialValue: situation?.palette ?? .ember)
        _style = State(initialValue: situation?.style)
        _linked = State(initialValue: Set(situation?.practiceList.map(\.uuid) ?? []))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Situation, e.g. “Before a hard conversation”", text: $title)
                    TextField("What it feels like (optional)", text: $detail, axis: .vertical).lineLimit(1...4)
                    Picker("Default tone", selection: $style) {
                        Text("As written").tag(VoiceStyle?.none)
                        ForEach(VoiceStyle.allCases) { Text($0.title).tag(VoiceStyle?.some($0)) }
                    }
                }
                Section("Look") {
                    PaletteSwatchPicker(palette: $palette)
                    DisclosureGroup {
                        SymbolPicker(symbol: $symbol)
                    } label: { Label("Symbol", systemImage: symbol) }
                }
                Section("Practices that help") {
                    // The whole library is long: the search field narrows it down.
                    ForEach(practices.filter { practiceSearch.isEmpty || $0.matches(search: practiceSearch) }) { practice in
                        Button {
                            if linked.contains(practice.uuid) { linked.remove(practice.uuid) } else { linked.insert(practice.uuid) }
                        } label: {
                            HStack {
                                Image(systemName: linked.contains(practice.uuid) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(linked.contains(practice.uuid) ? Tone.accentText : Tone.textSecondary)
                                Text(practice.title).foregroundStyle(Tone.textPrimary)
                                Spacer()
                                Text(practice.durationText).font(.caption).foregroundStyle(Tone.textSecondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(linked.contains(practice.uuid) ? .isSelected : [])
                    }
                }
                Section {
                    Button { app.sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.sheet = .aiPrompt(.situations) } } label: {
                        Label("Write new anchors with an AI instead", systemImage: "sparkles")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .searchable(text: $practiceSearch, prompt: Text(verbatim: tr("Find practices", "Übungen suchen")))
            .navigationTitle(situation == nil ? "New Anchor" : "Edit Anchor")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let spec = SituationSpec(id: situation?.externalID ?? newID(), title: title, detail: detail, symbol: symbol, palette: palette, style: style)
        let target: Situation
        if let situation {
            situation.apply(spec)
            target = situation
        } else {
            target = Situation(spec: spec, source: .custom, sortIndex: situations.count)
            context.insert(target)
        }
        // Links to hidden built-in practices aren't listed here – keep them, so restoring the built-ins brings them back.
        let hiddenLinks = (situation?.practices ?? []).filter(\.isArchived)
        target.practices = practices.filter { linked.contains($0.uuid) } + hiddenLinks
        try? context.save()
        dismiss()
    }

    /// Anchors with the same id are merged across devices (see `LibraryService.deduplicate`) – and the
    /// oldest one wins, so a new anchor named like an existing or hidden one would silently vanish.
    private func newID() -> String {
        let base = title.slug
        guard !base.isEmpty, situations.contains(where: { $0.externalID == base }) else { return base }
        return "\(base)-\(UUID().uuidString.prefix(6).lowercased())"
    }
}
