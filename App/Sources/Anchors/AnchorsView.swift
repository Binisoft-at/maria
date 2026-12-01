import SwiftUI
import SwiftData
import MariaCore

/// "How are you right now?" – situations with the practices that help.
struct AnchorsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \Situation.sortIndex) private var situations: [Situation]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("How are you right now?")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Pick what’s going on. Maria plays the anchor that fits – calm or motivational, in the voice you like.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                    ForEach(situations) { situation in
                        NavigationLink(value: situation) {
                            SituationCard(situation: situation)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if let first = situation.practiceList.first {
                                Button { play(first, in: situation, style: .calm) } label: { Label("Play calm", systemImage: "water.waves") }
                                Button { play(first, in: situation, style: .motivational) } label: { Label("Play motivational", systemImage: "bolt.heart") }
                            }
                            Button { app.sheet = .editSituation(situation) } label: { Label("Edit", systemImage: "pencil") }
                            Button(role: .destructive) {
                                context.delete(situation)
                                try? context.save()
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                    Button { app.sheet = .newSituation } label: {
                        VStack(spacing: 10) {
                            Image(systemName: "plus").font(.title)
                            Text("New anchor").font(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: 150)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
                generateCard
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .navigationTitle("Anchors")
        .navigationDestination(for: Situation.self) { SituationDetailView(situation: $0) }
        .navigationDestination(for: Practice.self) { PracticeDetailView(practice: $0) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .newSituation } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New anchor")
            }
        }
    }

    private var generateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Let an AI write anchors for your situations", systemImage: "sparkles")
                .font(.headline)
            Text("List what tends to throw you off. Maria builds a prompt; your AI answers with a CSV containing a calm and a motivational version for each situation.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button { app.sheet = .aiPrompt(.situations) } label: {
                Label("Create with AI", systemImage: "wand.and.stars")
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.ember.middle)
        }
        .padding(20)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func play(_ practice: Practice, in situation: Situation, style: VoiceStyle?) {
        situation.useCount += 1
        situation.lastUsedAt = Date()
        app.play(practice, context: context, style: style, contextTitle: situation.title)
    }
}

struct SituationCard: View {
    let situation: Situation

    var body: some View {
        let palette = situation.palette
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: situation.symbol)
                .font(.system(size: 30, weight: .light))
            Spacer(minLength: 0)
            Text(situation.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text("\(situation.practiceList.count) anchor\(situation.practiceList.count == 1 ? "" : "s")")
                .font(.caption)
                .opacity(0.8)
        }
        .foregroundStyle(palette.ink)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(palette.gradient))
        .shadow(color: palette.middle.opacity(0.25), radius: 12, y: 6)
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
                    MariaBackdrop(palette: palette, energy: 0.5)
                        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: situation.symbol).font(.system(size: 40, weight: .light))
                        Text(situation.title).font(.system(size: 30, weight: .bold, design: .rounded))
                        if !situation.detail.isEmpty {
                            Text(situation.detail).font(.headline).opacity(0.85)
                        }
                    }
                    .foregroundStyle(palette.ink)
                    .padding(24)
                }
                .frame(minHeight: 230)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Tone").font(.headline)
                    Picker("Tone", selection: $style) {
                        Text("As written").tag(VoiceStyle?.none)
                        Text("Calm").tag(VoiceStyle?.some(.calm))
                        Text("Meditative").tag(VoiceStyle?.some(.meditative))
                        Text("Motivational").tag(VoiceStyle?.some(.motivational))
                    }
                    .pickerStyle(.segmented)
                }

                SectionHeader(title: "Anchors", subtitle: "Shortest first")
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
                            Image(systemName: "play.fill").frame(width: 40, height: 40)
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.circle)
                        .tint(practice.palette.middle)
                    }
                    .padding(12)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                if situation.practiceList.isEmpty {
                    EmptyHint(symbol: "lifepreserver", title: "No practices linked", message: "Edit this anchor to link practices, or generate them with an AI.", actionTitle: "Edit") {
                        app.sheet = .editSituation(situation)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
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
                    ForEach(practices) { practice in
                        Button {
                            if linked.contains(practice.uuid) { linked.remove(practice.uuid) } else { linked.insert(practice.uuid) }
                        } label: {
                            HStack {
                                Image(systemName: linked.contains(practice.uuid) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(linked.contains(practice.uuid) ? Color.accentColor : Color.secondary)
                                Text(practice.title).foregroundStyle(.primary)
                                Spacer()
                                Text(practice.durationText).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section {
                    Button { app.sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.sheet = .aiPrompt(.situations) } } label: {
                        Label("Write new anchors with an AI instead", systemImage: "sparkles")
                    }
                }
            }
            .formStyle(.grouped)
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
        let spec = SituationSpec(id: situation?.externalID ?? title.slug, title: title, detail: detail, symbol: symbol, palette: palette, style: style)
        let target: Situation
        if let situation {
            situation.apply(spec)
            target = situation
        } else {
            target = Situation(spec: spec, source: .custom, sortIndex: situations.count)
            context.insert(target)
        }
        target.practices = practices.filter { linked.contains($0.uuid) }
        try? context.save()
        dismiss()
    }
}
