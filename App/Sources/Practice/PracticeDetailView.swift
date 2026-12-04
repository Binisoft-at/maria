import SwiftUI
import SwiftData
import MariaCore

struct PracticeDetailView: View {
    @Bindable var practice: Practice
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var style: VoiceStyle?
    @State private var expandedSegment: UUID?
    @State private var preparing = false
    @State private var prepareProgress: Double = 0
    @State private var prepareMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if practice.isDeleted || practice.modelContext == nil {
            ContentUnavailableView("Practice deleted", systemImage: "trash", description: Text("This practice no longer exists."))
                .task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    dismiss()
                }
        } else {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        let spec = practice.spec
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(spec)
                if !spec.summary.isEmpty {
                    Text(spec.summary)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                voiceCard(spec)
                timelineSection(spec)
                if !spec.notes.isEmpty { notesSection(spec) }
                organizeSection
                statsSection
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .navigationTitle(practice.title)
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    practice.isFavorite.toggle()
                    try? context.save()
                    Haptics.play(.light)
                } label: {
                    Image(systemName: practice.isFavorite ? "heart.fill" : "heart")
                }
                .accessibilityLabel(practice.isFavorite ? "Remove from favorites" : "Add to favorites")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu { PracticeContextMenu(practice: practice) } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }

    // MARK: Header

    private func header(_ spec: PracticeSpec) -> some View {
        ZStack(alignment: .bottomLeading) {
            MariaBackdrop(palette: spec.palette, energy: 0.5)
                .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: spec.symbol)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(spec.palette.ink)
                Text(spec.title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(spec.palette.ink)
                if !spec.subtitle.isEmpty {
                    Text(spec.subtitle).font(.headline).foregroundStyle(spec.palette.secondaryInk)
                }
                HStack(spacing: 8) {
                    metaChip(TimeCode.short(spec.duration), symbol: "clock", palette: spec.palette)
                    metaChip(spec.kind.title, symbol: spec.kind.symbol, palette: spec.palette)
                    if spec.soundscape != .silence {
                        metaChip(spec.soundscape.title, symbol: spec.soundscape.symbol, palette: spec.palette)
                    }
                }
                TimelineBar(segments: spec.segments, palette: spec.palette, height: 6)
                    .padding(.top, 4)
                Button {
                    app.play(practice, context: context, style: style)
                } label: {
                    Label("Begin", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(spec.palette.middle)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(24)
        }
        .frame(minHeight: 340)
    }

    private func metaChip(_ text: String, symbol: String, palette: Palette) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassEffect(.clear, in: .capsule)
    }

    // MARK: Voice

    private func voiceCard(_ spec: PracticeSpec) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Voice", systemImage: "waveform")
                    .font(.headline)
                Spacer()
                Picker("Style", selection: $style) {
                    Text("\(spec.style.title) (default)").tag(VoiceStyle?.none)
                    ForEach(VoiceStyle.allCases) { s in
                        Label(s.title, systemImage: s.symbol).tag(VoiceStyle?.some(s))
                    }
                }
                .pickerStyle(.menu)
            }
            let speechCount = Timeline(spec: spec).speechItems.count
            Text("\(speechCount) spoken lines · \(app.voice.usesElevenLabs ? app.voice.displayName(for: .primary) + " via ElevenLabs" : "Apple voice (add an ElevenLabs key in Settings for Dallin & co.)")")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if app.voice.usesElevenLabs {
                if preparing {
                    ProgressView(value: prepareProgress) { Text("Generating voice…").font(.caption) }
                } else {
                    Button {
                        Task { await prepareVoice(spec) }
                    } label: {
                        Label("Download voice for offline use", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.glass)
                }
                if let prepareMessage {
                    Text(prepareMessage).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func prepareVoice(_ spec: PracticeSpec) async {
        let effective: PracticeSpec = {
            guard let style else { return spec }
            var copy = spec
            copy.style = style
            copy.segments = spec.segments.map { var s = $0; s.style = nil; return s }
            return copy
        }()
        let items = Timeline(spec: effective).speechItems
        let resolved = app.voice.resolve(spec.voice)
        let voiceID = resolved.explicitID ?? app.voice.voiceID(for: resolved.choice)
        preparing = true
        prepareProgress = 0
        let result = await app.voice.prepare(items, voiceID: voiceID) { value in
            prepareProgress = value
        }
        preparing = false
        prepareMessage = result.failed == 0 ? "Voice ready – works offline now." : "\(result.failed) lines failed: \(result.error ?? "")"
    }

    // MARK: Timeline

    private func timelineSection(_ spec: PracticeSpec) -> some View {
        let starts = spec.segmentStarts
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Timeline", subtitle: "\(spec.segments.count) parts · tap to read")
            VStack(spacing: 0) {
                ForEach(Array(spec.segments.enumerated()), id: \.element.id) { index, segment in
                    let isExpanded = expandedSegment == segment.id
                    Button {
                        withAnimation(.snappy) { expandedSegment = isExpanded ? nil : segment.id }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text("\(TimeCode.clock(starts[index]))–\(TimeCode.clock(starts[index] + segment.duration))")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(segment.kind == .activity ? Color.orange : spec.palette.tint)
                                    .frame(width: 92, alignment: .leading)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Image(systemName: segment.kind.symbol).font(.caption)
                                        Text(segment.title.isEmpty ? segment.kind.title : segment.title).font(.body.weight(.semibold))
                                    }
                                    if !segment.caption.isEmpty {
                                        Text(segment.caption).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    if let breath = segment.breath, segment.kind == .breathe {
                                        Text(breath.summary).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            if isExpanded && !segment.text.isEmpty {
                                Text(SpeechScript.plainText(segment.text))
                                    .font(.callout)
                                    .italic()
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 104)
                                    .transition(.opacity)
                            }
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if index < spec.segments.count - 1 { Divider().padding(.leading, 120) }
                }
            }
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            if !spec.cues.isEmpty {
                DisclosureGroup("\(spec.cues.count) gentle reminders along the way") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(spec.cues) { cue in
                            HStack(alignment: .firstTextBaseline) {
                                Text(TimeCode.clock(cue.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
                                Text(SpeechScript.plainText(cue.text)).font(.subheadline)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func notesSection(_ spec: PracticeSpec) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Field notes")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(spec.notes) { note in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(note.title).font(.headline).foregroundStyle(spec.palette.tint)
                        Text(note.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(18)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(spec.palette.tint.opacity(0.08)))
                }
            }
        }
    }

    // MARK: Organize & stats

    private var organizeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Organize")
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Priority")
                    Spacer()
                    Picker("Priority", selection: $practice.priority) {
                        Text("None").tag(0)
                        Text("Low").tag(1)
                        Text("Medium").tag(2)
                        Text("High").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 280)
                }
                Toggle("Pinned to Today", isOn: $practice.isPinned)
                HStack {
                    Toggle("Planned", isOn: Binding(
                        get: { practice.plannedAt != nil },
                        set: { practice.plannedAt = $0 ? Calendar.current.date(byAdding: .hour, value: 2, to: Date()) : nil }
                    ))
                    if practice.plannedAt != nil {
                        DatePicker("", selection: Binding(get: { practice.plannedAt ?? Date() }, set: { practice.plannedAt = $0 }))
                            .labelsHidden()
                    }
                }
                if !practice.tags.isEmpty || !practice.collectionList.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(practice.collectionList) { c in
                                Label(c.name, systemImage: c.symbol).font(.caption.weight(.medium))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(c.palette.middle.opacity(0.18)))
                            }
                            ForEach(practice.tags, id: \.self) { t in
                                Text("#\(t)").font(.caption.weight(.medium))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            }
                        }
                    }
                }
            }
            .padding(20)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private var statsSection: some View {
        HStack(spacing: 12) {
            statTile("\(practice.playCount)", "times played")
            statTile(TimeCode.minutes(practice.totalPlayedSeconds), "total")
            statTile(practice.lastPlayedAt.map { $0.formatted(.relative(presentation: .named)) } ?? "–", "last time")
        }
    }

    private func statTile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
