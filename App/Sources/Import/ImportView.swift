import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import MariaCore
import BinisoftKit

/// 1 · build a prompt for any AI → 2 · paste/choose the CSV it returns → 3 · preview & import.
struct ImportView: View {
    let initialText: String?
    let preset: AIPrompt.Preset?
    /// Pushed inside another stack (Settings): no stack and no Close of its own – Back leads where you came from.
    var embedded = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app

    @State private var selectedPreset: AIPrompt.Preset
    @State private var goal: String
    /// Until you pick one, the AI writes in the app's language.
    @AppStorage("import.language") private var language = AppLanguage.current == .de ? "German" : "English"
    @State private var csvText: String
    @State private var result: ImportResult?
    @State private var showFileImporter = false
    @State private var prepareVoices = true
    @State private var copied = false
    /// Why the chosen file couldn't be read (shown under the paste field).
    @State private var loadError: String?

    init(initialText: String?, preset: AIPrompt.Preset?, embedded: Bool = false) {
        self.initialText = initialText
        self.preset = preset
        self.embedded = embedded
        let p = preset ?? .fromDocument
        _selectedPreset = State(initialValue: p)
        _goal = State(initialValue: p.goalTemplate)
        _csvText = State(initialValue: initialText ?? "")
        _result = State(initialValue: initialText.map { MariaCSV.parse($0) })
    }

    private var prompt: String {
        AIPrompt.make(goal: goal, preferredLanguage: language, language: language == "German" ? .de : .en)
    }

    var body: some View {
        if embedded {
            page
        } else {
            NavigationStack { page }
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                askCard
                pasteCard
                if let result { previewCard(result) }
            }
            .padding(20)
        }
        .pageBackground()
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .navigationTitle("Import from AI")
        .inlineNavigationTitle()
        .toolbar {
            if !embedded {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Import") { performImport() }
                    .disabled(result == nil || (result?.bundle.isEmpty ?? true))
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { outcome in
            switch outcome {
            case .success(let url): load(url)
            case .failure(let error): loadError = error.localizedDescription
            }
        }
        .onChange(of: csvText) { _, text in
            result = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : MariaCSV.parse(text)
            if !text.isEmpty { loadError = nil }
        }
    }

    // MARK: Step 1

    private var askCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepTitle(1, "Ask your AI", "ChatGPT, Claude, Gemini … any of them works.")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AIPrompt.Preset.allCases) { p in
                        FilterChip(title: p.title, symbol: p.symbol, isOn: selectedPreset == p, tint: Palette.lavender.top) {
                            selectedPreset = p
                            goal = p.goalTemplate
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            Text("What should the AI create?").font(.subheadline.weight(.semibold)).foregroundStyle(Tone.textPrimary)
            TextEditor(text: $goal)
                .frame(minHeight: 110)
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.surfaceRaised))
            Picker("Spoken language", selection: $language) {
                Text("English").tag("English")
                Text("German").tag("German")
            }
            .pickerStyle(.segmented)
            // Side by side while they fit; stacked at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { askActions }
                VStack(alignment: .leading, spacing: 10) { askActions }
            }
            Text("Tip: attach your PDF or notes (like the Ultra-Rest protocol) in the AI chat together with the prompt.")
                .font(.caption)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    @ViewBuilder
    private var askActions: some View {
        Button {
            Clipboard.copy(prompt)
            copied = true
            Haptics.play(.success)
        } label: {
            Label(copied ? "Copied" : "Copy prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.primaryAction)
        ShareLink(item: prompt) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.secondaryAction)
    }

    // MARK: Step 2

    private var pasteCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepTitle(2, "Bring the answer back", "Paste the CSV or choose the file.")
            // Side by side while they fit; stacked on narrow screens and at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { pasteActions }
                VStack(alignment: .leading, spacing: 10) { pasteActions }
            }
            TextEditor(text: $csvText)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 140)
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.surfaceRaised))
                .autocorrectionDisabled()
            if let loadError {
                Label { Text(verbatim: loadError) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(.caption)
                    .foregroundStyle(Tone.errorText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ShareLink(item: LazyCSV(name: "maria-example") { AIPrompt.exampleCSV.trimmingCharacters(in: .whitespacesAndNewlines) + "\n" }, preview: SharePreview("Maria example CSV")) {
                Label("Example file", systemImage: "doc.text")
                    .font(.caption)
                    .foregroundStyle(Tone.accentText)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    @ViewBuilder
    private var pasteActions: some View {
        PasteButton(payloadType: String.self) { strings in
            if let text = strings.first { csvText = text }
        }
        .buttonBorderShape(.capsule)
        Button { showFileImporter = true } label: {
            Label("Choose file…", systemImage: "folder")
        }
        .buttonStyle(.secondaryAction)
        if !csvText.isEmpty {
            Button(role: .destructive) { csvText = "" } label: {
                Text("Clear").foregroundStyle(Tone.errorText)
            }
            .buttonStyle(.secondaryAction)
        }
    }

    // MARK: Step 3

    private func previewCard(_ result: ImportResult) -> some View {
        let bundle = result.bundle
        return VStack(alignment: .leading, spacing: 14) {
            stepTitle(3, "Check & import", result.errors.isEmpty ? "Looks good." : "Some rows need attention.")
            HStack(spacing: 10) {
                countTile(bundle.practices.count, "practices", "square.stack")
                countTile(bundle.situations.count, "anchors", "lifepreserver")
                countTile(bundle.logs.count, "history", "book.closed")
                countTile(bundle.reminders.count, "reminders", "bell")
            }
            ForEach(bundle.practices) { practice in
                HStack(spacing: 12) {
                    Image(systemName: practice.symbol)
                        .foregroundStyle(practice.palette.ink)
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(practice.palette.gradient))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(practice.title).font(.subheadline.weight(.semibold)).foregroundStyle(Tone.textPrimary)
                        Text("\(TimeCode.short(practice.duration)) · \(practice.segments.count) parts · \(practice.cues.count) cues · \(practice.style.title)")
                            .font(.caption).foregroundStyle(Tone.textSecondary)
                    }
                    Spacer()
                    if LibraryService.practice(externalID: practice.id, in: context) != nil {
                        Text("Update")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Tone.warningText)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Tone.subtleSurface))
                    }
                }
            }
            if !result.issues.isEmpty {
                DisclosureGroup("\(result.errors.count) errors · \(result.warnings.count) notes") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(result.issues) { issue in
                            Label {
                                Text(issue.line > 0 ? String(localized: "Line \(issue.line): \(issue.message)") : issue.message).font(.caption)
                            } icon: {
                                Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "info.circle")
                                    .foregroundStyle(issue.severity == .error ? Tone.errorText : Tone.warningText)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
            if app.voice.usesElevenLabs && !bundle.practices.isEmpty {
                Toggle("Generate the voice right away (ElevenLabs)", isOn: $prepareVoices)
            }
            Button {
                performImport()
            } label: {
                Label("Import into Maria", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .disabled(bundle.isEmpty)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private func stepTitle(_ number: Int, _ title: LocalizedStringKey, _ subtitle: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(Tone.onSubtle)
                .frame(minWidth: 30, minHeight: 30)
                .background(Circle().fill(Tone.subtleSurface))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(Tone.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.subheadline).foregroundStyle(Tone.textSecondary)
            }
        }
    }

    private func countTile(_ value: Int, _ label: LocalizedStringKey, _ symbol: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.caption).foregroundStyle(Tone.textSecondary)
            Text("\(value)").font(.headline.monospacedDigit()).foregroundStyle(Tone.textPrimary)
            Text(label).font(.caption2).foregroundStyle(Tone.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.surfaceRaised))
    }

    // MARK: Actions

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            loadError = tr("“\(url.lastPathComponent)” couldn’t be read: \(error.localizedDescription)",
                           "„\(url.lastPathComponent)“ konnte nicht gelesen werden: \(error.localizedDescription)")
            return
        }
        // Spreadsheet apps often save "Unicode text" as UTF-16 (with a byte order mark).
        let utf16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        let text = (utf16 ? String(data: data, encoding: .utf16) : nil)
            ?? String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            loadError = tr("“\(url.lastPathComponent)” is empty.", "„\(url.lastPathComponent)“ ist leer.")
            return
        }
        loadError = nil
        csvText = text
    }

    private func performImport() {
        guard let bundle = result?.bundle, !bundle.isEmpty else { return }
        let summary = LibraryService.apply(bundle, source: .imported, in: context)
        app.show(String(localized: "Imported: \(summary.text)"))
        if prepareVoices && app.voice.usesElevenLabs {
            let voice = app.voice
            let specs = bundle.practices
            Task { @MainActor in
                var failed = 0
                for spec in specs {
                    let resolved = voice.resolve(spec.voice)
                    let voiceID = resolved.explicitID ?? voice.voiceID(for: resolved.choice)
                    let outcome = await voice.prepare(Timeline(spec: spec).speechItems, voiceID: voiceID) { _ in }
                    failed += outcome.failed
                }
                app.show(failed == 0 ? (specs.count == 1 ? String(localized: "Voices ready for 1 practice") : String(localized: "Voices ready for \(specs.count) practices")) : String(localized: "\(failed) voice lines failed – Apple voice will fill in"))
            }
        }
        dismiss()
    }
}
