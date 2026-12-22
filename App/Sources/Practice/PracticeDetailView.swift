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
    /// Set once the clips on disk have been looked at – the "no complete audio" line waits for it, so it doesn't flash.
    @State private var offlineChecked = false
    @State private var breathing: BreathingOptions = .standard
    /// Organize and the play counts wait behind "More" – the page leads with what plays.
    @State private var showsMore = false
    /// The decoded practice, kept until the practice changes (decoding its timeline on every redraw was the most
    /// expensive part of this screen).
    @State private var specCache: SpecCache?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
        // Breathing practices that carry a safety note show it up front, not only among the field notes.
        let safety = Self.safetyNote(in: spec)
        let notes = spec.notes.filter { $0.id != safety?.id }
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(spec)
                VStack(alignment: .leading, spacing: 34) {
                    if !spec.summary.isEmpty {
                        Text(spec.summary)
                            .font(.title3)
                            .foregroundStyle(Tone.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let safety { safetyCard(safety) }
                    infoRow(spec)
                    if base.hasBreathing { breathingSection(base).id("breathing") }
                    journey(spec)
                    if !notes.isEmpty { notesSection(notes) }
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
        .pageBackground()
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
                .font(.largeTitle.weight(.bold))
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
            .background(Capsule().fill(Tone.subtleSurface))
            .foregroundStyle(Tone.onSubtle)
    }

    // MARK: Safety

    /// A breathing practice's own safety note ("Safety" / "Sicherheit") – shown up front, before Start, instead of
    /// only among the field notes at the bottom.
    static func safetyNote(in spec: PracticeSpec) -> PracticeNote? {
        guard spec.kind == .breathing || spec.hasBreathing else { return nil }
        return spec.notes.first { note in
            let title = note.title.trimmingCharacters(in: .whitespaces).lowercased()
            return title.hasPrefix("safety") || title.hasPrefix("sicherheit")
        }
    }

    private func safetyCard(_ note: PracticeNote) -> some View {
        VStack(alignment: .leading, spacing: Gap.xs) {
            Label {
                Text(note.title)
            } icon: {
                Image(systemName: "exclamationmark.shield")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Tone.warningText)
            .accessibilityAddTraits(.isHeader)
            Text(note.text)
                .font(.callout)
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
        .accessibilityElement(children: .combine)
    }

    // MARK: Breathing

    /// Guided or quick, and how many cycles – remembered per practice on this device.
    private func breathingSection(_ base: PracticeSpec) -> some View {
        let indices = base.breathingSegmentIndices
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: String(localized: "Your breathing"), subtitle: String(localized: "Remembered for this practice on this device"))
            VStack(alignment: .leading, spacing: 16) {
                if base.isBreathingFocused {
                    Picker("Version", selection: $breathing.mode.animation(Pace.ui)) {
                        ForEach(BreathingOptions.Mode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(breathing.mode.detail)
                        .font(.subheadline)
                        .foregroundStyle(Tone.textSecondary)
                    Divider()
                }
                ForEach(Array(indices.enumerated()), id: \.offset) { ordinal, index in
                    cyclesRow(base, ordinal: ordinal, index: index, showsTitle: indices.count > 1)
                }
                Divider()
                BreathVoiceControl(font: .subheadline)
                if !breathing.isStandard {
                    Button {
                        withAnimation(Pace.ui) { breathing = .standard }
                    } label: {
                        Label("Back to the written version", systemImage: "arrow.uturn.backward")
                            .font(.subheadline)
                            .foregroundStyle(Tone.accentText)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .tint(Tone.accentText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
        }
    }

    private func cyclesRow(_ base: PracticeSpec, ordinal: Int, index: Int, showsTitle: Bool) -> some View {
        let segment = base.segments[index]
        let pattern = segment.breath ?? .coherent
        let written = base.writtenCycles(ofSegment: index)
        let current = breathing.cycles(at: ordinal) ?? written
        let binding = Binding<Int>(
            get: { current },
            set: { value in withAnimation(Pace.ui) { breathing.setCycles(value == written ? nil : value, at: ordinal) } }
        )
        return Stepper(value: binding, in: 1...200) {
            VStack(alignment: .leading, spacing: 3) {
                if showsTitle {
                    Text(segment.title.isEmpty ? String(localized: "Breathing") : segment.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Tone.textSecondary)
                }
                Text("\(current) cycles")
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
                Text("\(pattern.summary) · \(TimeCode.short(Double(current) * pattern.cycleDuration))\(current == written ? " · " + String(localized: "as written") : "")")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Tone.textSecondary)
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
                        withAnimation(Pace.ui) { expandedSegment = isExpanded ? nil : segment.id }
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
                                    .foregroundStyle(Tone.textSecondary)
                                Text(segment.title.isEmpty ? segment.kind.title : segment.title)
                                    .font(.headline)
                                    .foregroundStyle(Tone.textPrimary)
                                if !segment.caption.isEmpty {
                                    Text(segment.caption)
                                        .font(.subheadline)
                                        .foregroundStyle(Tone.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let breath = segment.breath, segment.kind == .breathe {
                                    Label(breath.summary, systemImage: "wind")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Tone.accentText)
                                }
                                if isExpanded && !segment.text.isEmpty {
                                    Text("“\(SpeechScript.plainText(segment.text))”")
                                        .font(.callout)
                                        .italic()
                                        .foregroundStyle(Tone.textSecondary)
                                        .padding(.top, 4)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                            .padding(.bottom, isLast ? 0 : 24)
                            Spacer(minLength: 0)
                            if !segment.text.isEmpty {
                                Image(systemName: isExpanded ? "chevron.up" : "text.quote")
                                    .font(.caption)
                                    .foregroundStyle(Tone.textSecondary)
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
                                    .foregroundStyle(Tone.textSecondary)
                                    .frame(minWidth: 46, alignment: .leading)
                                Text(SpeechScript.plainText(cue.text))
                                    .font(.subheadline)
                                    .italic()
                                    .foregroundStyle(Tone.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    Label("\(spec.cues.count) gentle reminders along the way", systemImage: "quote.bubble")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Tone.onSubtle)
                }
                .tint(Tone.accentText)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.subtleSurface))
            }
        }
    }

    private func notesSection(_ notes: [PracticeNote]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: String(localized: "Field notes"), subtitle: String(localized: "To read, not to hear"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(notes) { note in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(note.title)
                                .font(.headline)
                                .foregroundStyle(Tone.accentText)
                            Text(note.text)
                                .font(.subheadline)
                                .foregroundStyle(Tone.textPrimary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .frame(width: 270, alignment: .topLeading)
                        .frame(minHeight: 200, alignment: .topLeading)
                        .surfaceCard()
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
                        .foregroundStyle(Tone.textPrimary)
                    Text(verbatim: "· " + (style ?? spec.style).title)
                        .font(.subheadline)
                        .foregroundStyle(Tone.textSecondary)
                }
                if app.voice.usesElevenLabs {
                    Text("\(speechCount) spoken lines, generated with ElevenLabs.")
                        .font(.subheadline)
                        .foregroundStyle(Tone.textSecondary)
                } else {
                    Text(verbatim: tr("\(speechCount) spoken lines in the Apple voice.", "\(speechCount) gesprochene Sätze in der Apple-Stimme."))
                        .font(.subheadline)
                        .foregroundStyle(Tone.textSecondary)
                    Button {
                        app.openSettings(.voice)
                    } label: {
                        Label { Text(verbatim: tr("Set up a natural voice", "Natürliche Stimme einrichten")) } icon: { Image(systemName: "waveform") }
                    }
                    .buttonStyle(.secondaryAction)
                }
                if app.voice.usesElevenLabs {
                    if preparing {
                        ProgressView(value: prepareProgress) { Text("Generating voice…").font(.caption).foregroundStyle(Tone.textSecondary) }
                            .tint(Tone.accentText)
                    } else if offlineReady {
                        // Nothing to download – say so instead of offering the button again.
                        Label { Text(verbatim: tr("Ready offline – every line is on this device.", "Offline bereit – alle Sätze sind auf diesem Gerät.")) } icon: {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Tone.successText)
                    } else {
                        if offlineChecked && speechCount > 0 {
                            // Not every line is on this device yet: say so plainly, next to the way to fix it.
                            Label {
                                Text(verbatim: tr("This content doesn't have complete audio yet.", "Für diesen Inhalt liegt noch kein vollständiges Audio vor."))
                            } icon: {
                                Image(systemName: "exclamationmark.circle")
                            }
                            .font(.subheadline)
                            .foregroundStyle(Tone.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        Button {
                            Task { await prepareVoice(spec) }
                        } label: {
                            Label("Download for offline use", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.secondaryAction)
                    }
                    if let prepareMessage {
                        Text(prepareMessage).font(.caption).foregroundStyle(Tone.errorText)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
            .task(id: style) {
                // After the screen has settled: it builds the timeline and looks for every clip on disk.
                do { try await Task.sleep(nanoseconds: 400_000_000) } catch { return }
                offlineReady = isOfflineReady(spec)
                offlineChecked = true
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
        DisclosureGroup(isExpanded: $showsMore.animation(Pace.ui)) {
            VStack(alignment: .leading, spacing: 16) {
                organizeSection
                statsSection
            }
            .padding(.top, 14)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: tr("More", "Mehr"))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                Text(verbatim: moreSummary)
                    .font(.subheadline)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
        .tint(Tone.textSecondary)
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
                                    .foregroundStyle(Tone.onSubtle)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(Tone.subtleSurface))
                            }
                            ForEach(practice.tags, id: \.self) { t in
                                Text("#\(t)").font(.caption.weight(.medium))
                                    .foregroundStyle(Tone.onSubtle)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(Tone.subtleSurface))
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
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
            Text(value).timerFont(20, weight: .semibold).foregroundStyle(Tone.textPrimary).lineLimit(2).minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
            Text(label).font(.caption).foregroundStyle(Tone.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, Gap.xxs)
        .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.surfaceRaised))
    }

    // MARK: Begin bar

    private func beginBar(_ spec: PracticeSpec) -> some View {
        // Side by side; stacked at accessibility text sizes so neither label is cut.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Gap.xs))
            : AnyLayout(HStackLayout(spacing: Gap.s))
        // Quick breathing takes a minute or two – show the exact length then.
        let length = spec.duration < 600 ? TimeCode.short(spec.duration) : TimeCode.minutes(spec.duration)
        return layout {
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
                .fixedSize()
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.secondaryAction)
            .accessibilityLabel("Voice style: \((style ?? spec.style).title)")
            Button {
                app.play(practice, context: context, style: style)
            } label: {
                Label {
                    Text(verbatim: tr("Start", "Starten") + " · " + length)
                } icon: {
                    Image(systemName: "play.fill")
                }
                // One line beside the voice menu (it stacks at accessibility sizes instead).
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background {
            // Content fades out under the bar instead of running behind the buttons.
            Rectangle()
                .fill(Tone.background)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.55)], startPoint: .top, endPoint: .bottom))
                .padding(.top, -28)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }
}
