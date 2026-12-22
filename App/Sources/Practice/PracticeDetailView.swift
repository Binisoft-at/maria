import SwiftUI
import SwiftData
import MariaCore

struct PracticeDetailView: View {
    @Bindable var practice: Practice
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var style: VoiceStyle?
    @State private var expandedSegment: UUID?
    @State private var preparing = false
    @State private var prepareProgress: Double = 0
    @State private var prepareMessage: String?
    @State private var offlineReady = false
    @State private var breathing: BreathingOptions = .standard
    /// Organize and the play counts wait behind "More" – the page leads with what plays.
    @State private var showsMore = false
    /// The decoded practice, kept until the practice changes (decoding its timeline on every redraw was the most
    /// expensive part of this screen).
    @State private var specCache: SpecCache?

    private struct SpecCache {
        let key: SpecKey
        let spec: PracticeSpec
    }

    /// Which practice in which version the cache holds (seeded practices can share one `updatedAt`).
    private struct SpecKey: Equatable {
        let id: PersistentIdentifier
        let stamp: Date
    }

    private var specKey: SpecKey { SpecKey(id: practice.persistentModelID, stamp: practice.updatedAt) }

    private static let headerHeight: CGFloat = 470

    private var baseSpec: PracticeSpec {
        if let specCache, specCache.key == specKey { return specCache.spec }
        return practice.spec
    }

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
        let base = baseSpec
        // What will actually play: the practice with this device's breathing choices.
        let spec = base.applying(breathing)
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(spec)
                VStack(alignment: .leading, spacing: 34) {
                    if !spec.summary.isEmpty {
                        Text(spec.summary)
                            .font(.system(.title3, design: .serif))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    infoRow(spec)
                    if base.hasBreathing { breathingSection(base).id("breathing") }
                    journey(spec)
                    if !spec.notes.isEmpty { notesSection(spec) }
                    voiceSection(spec)
                    moreSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 26)
                .padding(.bottom, 40)
            }
        }
        #if DEBUG
        .task {
            // Screenshot run: show the breathing controls instead of the header.
            guard ScreenshotMode.screen == "detail-breathing" else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            proxy.scrollTo("breathing", anchor: .top)
        }
        #endif
        }
        .scrollIndicators(.hidden)
        #if os(iOS)
        .ignoresSafeArea(edges: .top)
        .navigationTitle("")
        #else
        .navigationTitle(practice.title)
        #endif
        .transparentNavigationBar()
        .safeAreaInset(edge: .bottom) { beginBar(spec) }
        .task(id: specKey) {
            let key = specKey
            if specCache?.key != key {
                specCache = SpecCache(key: key, spec: practice.spec)
            }
        }
        .onAppear { breathing = BreathingStore.options(for: base.id) }
        .onChange(of: breathing) { _, options in BreathingStore.save(options, for: base.id) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    practice.isFavorite.toggle()
                    try? context.save()
                    Haptics.play(.light)
                } label: {
                    Image(systemName: practice.isFavorite ? "heart.fill" : "heart")
                        .symbolEffect(.bounce, value: practice.isFavorite)
                }
                .accessibilityLabel(practice.isFavorite ? "Remove from favorites" : "Add to favorites")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu { PracticeContextMenu(practice: practice) } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More")
            }
        }
    }

    // MARK: Header

    private func header(_ spec: PracticeSpec) -> some View {
        // The texts set the height (at least the designed one, more at big text sizes); the art fills it from behind.
        VStack(alignment: .leading, spacing: 8) {
            Label(spec.kind.title, systemImage: spec.symbol)
                .font(.eyebrow)
                .tracking(1.4)
                .textCase(.uppercase)
                .opacity(0.9)
            Text(spec.title)
                .displayFont(40)
                .lineLimit(4)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !spec.subtitle.isEmpty {
                Text(spec.subtitle)
                    .font(.headline)
                    .opacity(0.85)
            }
            TimelineBar(segments: spec.segments, palette: spec.palette, height: 5)
                .padding(.top, 10)
                .opacity(0.9)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.bottom, 26)
        .padding(.top, 140)
        .frame(minHeight: Self.headerHeight, alignment: .bottomLeading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .background {
            ZStack {
                PracticeArt(seed: practice.artSeed, palette: spec.palette, motif: spec.artMotif)
                    .visualEffect { content, proxy in
                        // Stretch when pulled down.
                        let pull = max(0, proxy.frame(in: .scrollView(axis: .vertical)).minY)
                        return content
                            .scaleEffect(1 + pull / 470, anchor: .bottom)
                            .offset(y: -pull / 2)
                    }
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.3), location: 0),
                        .init(color: .black.opacity(0), location: 0.25),
                        .init(color: .black.opacity(0), location: 0.45),
                        .init(color: .black.opacity(0.6), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .clipped()
    }

    private func infoRow(_ spec: PracticeSpec) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                infoPill(TimeCode.short(spec.duration), "clock")
                infoPill(String(localized: "\(spec.segments.count) parts"), "point.3.connected.trianglepath.dotted")
                infoPill((style ?? spec.style).title, (style ?? spec.style).symbol)
                if spec.soundscape != .silence {
                    infoPill(spec.soundscape.title, spec.soundscape.symbol)
                }
                // Synced or imported data could hold any number – never index past the three levels.
                if (1...3).contains(practice.priority) {
                    infoPill(["", String(localized: "Low priority"), String(localized: "Medium priority"), String(localized: "High priority")][practice.priority], "exclamationmark.circle")
                }
            }
        }
        .scrollClipDisabled()
    }

    private func infoPill(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(practice.palette.tint.opacity(0.12)))
            .foregroundStyle(.primary)
    }

    // MARK: Breathing

    /// Guided or quick, and how many cycles – remembered per practice on this device.
    private func breathingSection(_ base: PracticeSpec) -> some View {
        let indices = base.breathingSegmentIndices
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: String(localized: "Your breathing"), subtitle: String(localized: "Remembered for this practice on this device"))
            VStack(alignment: .leading, spacing: 16) {
                if base.isBreathingFocused {
                    Picker("Version", selection: $breathing.mode.animation(.snappy)) {
                        ForEach(BreathingOptions.Mode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(breathing.mode.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Divider()
                }
                ForEach(Array(indices.enumerated()), id: \.offset) { ordinal, index in
                    cyclesRow(base, ordinal: ordinal, index: index, showsTitle: indices.count > 1)
                }
                Divider()
                BreathVoiceControl(font: .subheadline)
                if !breathing.isStandard {
                    Button {
                        withAnimation(.snappy) { breathing = .standard }
                    } label: {
                        Label("Back to the written version", systemImage: "arrow.uturn.backward")
                            .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                    .tint(base.palette.tint)
                }
            }
            .padding(20)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private func cyclesRow(_ base: PracticeSpec, ordinal: Int, index: Int, showsTitle: Bool) -> some View {
        let segment = base.segments[index]
        let pattern = segment.breath ?? .coherent
        let written = base.writtenCycles(ofSegment: index)
        let current = breathing.cycles(at: ordinal) ?? written
        let binding = Binding<Int>(
            get: { current },
            set: { value in withAnimation(.snappy) { breathing.setCycles(value == written ? nil : value, at: ordinal) } }
        )
        return Stepper(value: binding, in: 1...200) {
            VStack(alignment: .leading, spacing: 3) {
                if showsTitle {
                    Text(segment.title.isEmpty ? String(localized: "Breathing") : segment.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text("\(current) cycles")
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
                Text("\(pattern.summary) · \(TimeCode.short(Double(current) * pattern.cycleDuration))\(current == written ? " · " + String(localized: "as written") : "")")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityValue("\(current) cycles")
    }

    // MARK: Journey

    private func journey(_ spec: PracticeSpec) -> some View {
        let starts = spec.segmentStarts
        return VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: String(localized: "The journey"), subtitle: String(localized: "Tap a part to read what is spoken"))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(spec.segments.enumerated()), id: \.element.id) { index, segment in
                    let isLast = index == spec.segments.count - 1
                    let isExpanded = expandedSegment == segment.id
                    let accent = segment.kind == .activity ? Color.orange : spec.palette.tint
                    Button {
                        withAnimation(.snappy) { expandedSegment = isExpanded ? nil : segment.id }
                    } label: {
                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 0) {
                                ZStack {
                                    Circle().fill(accent.opacity(0.16)).frame(width: 30, height: 30)
                                    Image(systemName: segment.kind.symbol)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(accent)
                                }
                                if !isLast {
                                    Rectangle()
                                        .fill(accent.opacity(0.22))
                                        .frame(width: 2)
                                        .frame(maxHeight: .infinity)
                                }
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(TimeCode.clock(starts[index])) · \(TimeCode.short(segment.duration))")
                                    .font(.caption.monospacedDigit().weight(.medium))
                                    .foregroundStyle(.secondary)
                                Text(segment.title.isEmpty ? segment.kind.title : segment.title)
                                    .font(.displayTitle3)
                                    .foregroundStyle(.primary)
                                if !segment.caption.isEmpty {
                                    Text(segment.caption)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let breath = segment.breath, segment.kind == .breathe {
                                    Label(breath.summary, systemImage: "wind")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(accent)
                                }
                                if isExpanded && !segment.text.isEmpty {
                                    Text("“\(SpeechScript.plainText(segment.text))”")
                                        .font(.system(.callout, design: .serif))
                                        .italic()
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 4)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                            .padding(.bottom, isLast ? 0 : 24)
                            Spacer(minLength: 0)
                            if !segment.text.isEmpty {
                                Image(systemName: isExpanded ? "chevron.up" : "text.quote")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 6)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if !spec.cues.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(spec.cues) { cue in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(TimeCode.clock(cue.at))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 46, alignment: .leading)
                                Text(SpeechScript.plainText(cue.text))
                                    .font(.system(.subheadline, design: .serif))
                                    .italic()
                            }
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    Label("\(spec.cues.count) gentle reminders along the way", systemImage: "quote.bubble")
                        .font(.subheadline.weight(.medium))
                }
                .tint(spec.palette.tint)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(spec.palette.tint.opacity(0.07)))
            }
        }
    }

    private func notesSection(_ spec: PracticeSpec) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: String(localized: "Field notes"), subtitle: String(localized: "To read, not to hear"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(spec.notes) { note in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(note.title)
                                .font(.displayTitle3)
                                .foregroundStyle(spec.palette.tint)
                            Text(note.text)
                                .font(.subheadline)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .frame(width: 270, alignment: .topLeading)
                        .frame(minHeight: 200, alignment: .topLeading)
                        .padding(20)
                        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(spec.palette.tint.opacity(0.08)))
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
        }
    }

    // MARK: Voice

    private func voiceSection(_ spec: PracticeSpec) -> some View {
        let speechCount = Timeline(spec: spec).speechItems.count
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: String(localized: "Voice"))
            VStack(alignment: .leading, spacing: 12) {
                // The style is chosen once, next to Start below.
                HStack(spacing: 8) {
                    Text(voiceName(spec))
                        .font(.headline)
                    Text(verbatim: "· " + (style ?? spec.style).title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if app.voice.usesElevenLabs {
                    Text("\(speechCount) spoken lines, generated with ElevenLabs.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: tr("\(speechCount) spoken lines in the Apple voice.", "\(speechCount) gesprochene Sätze in der Apple-Stimme."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        app.openSettings(.voice)
                    } label: {
                        Label { Text(verbatim: tr("Set up a natural voice", "Natürliche Stimme einrichten")) } icon: { Image(systemName: "waveform") }
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                }
                if app.voice.usesElevenLabs {
                    if preparing {
                        ProgressView(value: prepareProgress) { Text("Generating voice…").font(.caption) }
                            .tint(spec.palette.tint)
                    } else if offlineReady {
                        // Nothing to download – say so instead of offering the button again.
                        Label { Text(verbatim: tr("Ready offline – every line is on this device.", "Offline bereit – alle Sätze sind auf diesem Gerät.")) } icon: {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(spec.palette.tint)
                    } else {
                        Button {
                            Task { await prepareVoice(spec) }
                        } label: {
                            Label("Download for offline use", systemImage: "arrow.down.circle")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glass)
                    }
                    if let prepareMessage {
                        Text(prepareMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .task(id: style) {
                // After the screen has settled: it builds the timeline and looks for every clip on disk.
                do { try await Task.sleep(nanoseconds: 400_000_000) } catch { return }
                offlineReady = isOfflineReady(spec)
            }
        }
    }

    /// The voice a session of this practice starts with (the practice's own voice, else the default choice).
    private func voiceName(_ spec: PracticeSpec) -> String {
        guard app.voice.usesElevenLabs else { return String(localized: "Apple voice") }
        let resolved = app.voice.resolve(spec.voice)
        if resolved.choice == .primary, let explicit = resolved.explicitID {
            return app.voice.voices.first(where: { $0.id == explicit })?.name ?? app.voice.displayName(for: .primary)
        }
        let choice = spec.voice.isEmpty ? (VoiceChoice(rawValue: Prefs.string(Prefs.defaultVoiceChoice)) ?? .primary) : resolved.choice
        return app.voice.displayName(for: choice)
    }

    /// Exactly what the player will speak, and in which voice – so the download covers what a session needs
    /// (the default voice choice and the spoken breathing cues included).
    private func voicePlan(_ spec: PracticeSpec) -> (items: [SpeechItem], voiceID: String?) {
        var effective = spec
        if let style {
            effective.style = style
            effective.segments = spec.segments.map { var s = $0; s.style = nil; return s }
        }
        let items = PlayerModel.speechItems(Timeline(spec: effective), style: effective.style)
        return (items, PlayerModel.startVoiceID(for: spec, voice: app.voice))
    }

    /// True when no line is missing (or the practice speaks with the Apple voice, which needs nothing).
    private func isOfflineReady(_ spec: PracticeSpec) -> Bool {
        let plan = voicePlan(spec)
        return app.voice.missingClips(plan.items, voiceID: plan.voiceID).isEmpty
    }

    private func prepareVoice(_ spec: PracticeSpec) async {
        let plan = voicePlan(spec)
        preparing = true
        prepareProgress = 0
        prepareMessage = nil
        let result = await app.voice.prepare(plan.items, voiceID: plan.voiceID) { value in
            prepareProgress = value
        }
        preparing = false
        // Success shows as "Ready offline" above; only failures need words.
        prepareMessage = result.failed == 0 ? nil : String(localized: "\(result.failed) lines failed: \(result.error ?? "")")
        offlineReady = isOfflineReady(spec)
    }

    // MARK: Organize & stats

    private var moreSection: some View {
        DisclosureGroup(isExpanded: $showsMore.animation(.snappy)) {
            VStack(alignment: .leading, spacing: 16) {
                organizeSection
                statsSection
            }
            .padding(.top, 14)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: tr("More", "Mehr"))
                    .font(.displayTitle2)
                    .foregroundStyle(.primary)
                Text(verbatim: moreSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
        .tint(.secondary)
    }

    /// "Played 4× · pinned · planned" – what hides behind More, at a glance.
    private var moreSummary: String {
        let count = practice.playCount
        var parts: [String] = [count == 0 ? tr("Not played yet", "Noch nicht gespielt")
                               : count == 1 ? tr("Played once", "Einmal gespielt")
                               : tr("Played \(count)×", "\(count)× gespielt")]
        if practice.isPinned { parts.append(tr("pinned", "angeheftet")) }
        if practice.plannedAt != nil { parts.append(tr("planned", "geplant")) }
        if practice.priority > 0 { parts.append(tr("priority", "Priorität")) }
        return parts.joined(separator: " · ")
    }

    private var organizeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Priority").font(.subheadline.weight(.medium))
                    Picker("Priority", selection: $practice.priority) {
                        Text("None").tag(0)
                        Text("Low").tag(1)
                        Text("Medium").tag(2)
                        Text("High").tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                Divider()
                Toggle("Pinned to Today", isOn: $practice.isPinned)
                Divider()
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
                    Divider()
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
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private var statsSection: some View {
        HStack(spacing: 12) {
            statTile("\(practice.playCount)", "times played")
            statTile(TimeCode.minutes(practice.totalPlayedSeconds), "in total")
            statTile(practice.lastPlayedAt.map { $0.formatted(.relative(presentation: .named)) } ?? "–", "last time")
        }
    }

    private func statTile(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 4) {
            Text(value).timerFont(20, weight: .semibold).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(practice.palette.tint.opacity(0.07)))
    }

    // MARK: Begin bar

    private func beginBar(_ spec: PracticeSpec) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Menu {
                    Picker("Voice style", selection: $style) {
                        Text("\(spec.style.title) (default)").tag(VoiceStyle?.none)
                        ForEach(VoiceStyle.allCases) { s in
                            Label(s.title, systemImage: s.symbol).tag(VoiceStyle?.some(s))
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: (style ?? spec.style).symbol)
                        Text((style ?? spec.style).title)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2).opacity(0.6)
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .frame(height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .accessibilityLabel("Voice style: \((style ?? spec.style).title)")
                Button {
                    app.play(practice, context: context, style: style)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text(verbatim: tr("Start", "Starten"))
                        // Quick breathing takes a minute or two – show the exact length then.
                        Text("· \(spec.duration < 600 ? TimeCode.short(spec.duration) : TimeCode.minutes(spec.duration))").opacity(0.8)
                    }
                    .font(.headline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                }
                .buttonStyle(.glassProminent)
                .tint(spec.palette.middle)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background {
            // Content fades out under the bar instead of running through the glass.
            Rectangle()
                .fill(.background)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.55)], startPoint: .top, endPoint: .bottom))
                .padding(.top, -28)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }
}
