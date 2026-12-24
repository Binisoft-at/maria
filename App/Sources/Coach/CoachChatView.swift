import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

/// The chat with Maria, the AI coach – the one place where Maria speaks with generated text (buddy design stage 2).
/// Every answer is labelled "Maria · AI"; the figure appears only while the chat is empty, rows use the small
/// avatar. Until the key, consent and model are set up, the kit's setup steps sit above the (disabled) input.
struct CoachChatView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var modelContext
    @AppStorage(BuddyPresence.storageKey) private var storedPresence = BuddyPresence.compact.rawValue
    @State private var confirmNewChat = false
    @State private var showsSentLog = false
    @State private var sisterKeyFound = false
    @FocusState private var inputFocused: Bool

    private static let bottomID = "coach-bottom"

    private var model: CoachChatModel { CoachChatModel.shared }
    private var presence: BuddyPresence { BuddyPresence(rawValue: storedPresence) ?? .compact }
    private var isReady: Bool { app.ai.readiness == .ready }
    /// Messages can go out: set up, and not the screenshot demo.
    private var canSend: Bool { isReady && !model.isDemo }
    /// The field takes text (in the demo chat it only looks ready; the setup shot shows it as before setup).
    private var canType: Bool { canSend || (model.isDemo && !model.isDemoSetup) }
    private var canSendInput: Bool { canSend && !model.input.trimmed.isEmpty && !model.isWorking }
    /// The screenshot demo chat shows the coach as it looks once set up; the empty demo (`coach-setup`) shows the setup.
    private var showsSetup: Bool { !isReady && (!model.isDemo || model.isDemoSetup) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Gap.m) {
                    if model.items.isEmpty {
                        greeting
                    } else {
                        CoachDisclaimer()
                            .padding(.bottom, Gap.xxs)
                    }
                    ForEach(model.items) { item in
                        row(for: item)
                            .id(item.id)
                    }
                    if model.isWorking {
                        CoachDraftRow(showsAvatar: presence.showsFigure)
                    }
                    if !model.isWorking {
                        afterTurn
                    }
                    if showsSetup {
                        setup
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomID)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, Gap.page)
                .padding(.top, Gap.s)
                .padding(.bottom, Gap.m)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.items.count) { _, _ in scrollToEnd(proxy) }
            .onChange(of: model.isWorking) { _, _ in scrollToEnd(proxy) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { inputBar }
        .pageBackground()
        .navigationTitle(Text(verbatim: tr("Maria coach", "Maria-Coach")))
        .inlineNavigationTitle()
        .coachHidesTabBar()
        .toolbar {
            ToolbarItem(placement: .primaryAction) { menu }
        }
        .confirmationDialog(Text(verbatim: tr("Start a new chat?", "Neuen Chat beginnen?")), isPresented: $confirmNewChat,
                            titleVisibility: .visible) {
            Button(tr("New chat", "Neuer Chat"), role: .destructive) { model.clearChat() }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(verbatim: tr("This chat is deleted on this device. Your goals, notes and journal stay.",
                              "Dieser Chat wird auf diesem Gerät gelöscht. Deine Ziele, Notizen und dein Tagebuch bleiben."))
        }
        .sheet(isPresented: $showsSentLog) {
            NavigationStack {
                SentLogView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Done", "Fertig")) { showsSentLog = false }
                        }
                    }
            }
            .macOSOnly { $0.frame(minWidth: 560, idealWidth: 640, minHeight: 520, idealHeight: 680) }
        }
        .task {
            model.load()
            refreshSisterKey()
        }
        .onChange(of: app.ai.hasKey) { _, _ in refreshSisterKey() }
    }

    // MARK: Empty chat

    private static var suggestions: [String] {
        [
            tr("How am I doing according to my data?", "Wie geht's mir laut meinen Daten?"),
            tr("Push me for this week", "Push mich für diese Woche"),
            tr("I'm not doing well right now", "Mir geht's gerade nicht gut"),
            tr("Help me set a goal", "Hilf mir, ein Ziel zu setzen"),
            tr("Weekly review", "Wochenrückblick"),
        ]
    }

    private var greeting: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            if presence.showsFigure {
                BuddyFigure(pose: .explaining, size: presence == .full ? 112 : 88)
            }
            VStack(alignment: .leading, spacing: Gap.xs) {
                Text(verbatim: tr("Maria · AI coach", "Maria · KI-Coach"))
                    .eyebrowStyle()
                    .foregroundStyle(Tone.accentText)
                Text(verbatim: tr("Talk with me", "Rede mit mir"))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: tr("About hard days and big goals. I look at what you record in Maria and tell you honestly what I see – and what your next step could be.",
                                  "Über schwere Tage und große Ziele. Ich schaue mir an, was du in Maria festhältst, und sage dir ehrlich, was ich sehe – und was dein nächster Schritt sein könnte."))
                    .font(.callout)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            CoachChipFlow(spacing: Gap.xs).callAsFunction {
                ForEach(Self.suggestions, id: \.self) { suggestion in
                    Button {
                        model.send(suggestion, ai: app.ai)
                    } label: {
                        Text(verbatim: suggestion)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Tone.onSubtle)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, Gap.s)
                            .padding(.vertical, Gap.xs)
                            .background(Capsule().fill(Tone.subtleSurface))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend || model.isWorking)
                    .opacity(canSend || model.isDemo ? 1 : 0.5)
                }
            }
            CoachDisclaimer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Gap.s)
    }

    // MARK: Rows

    @ViewBuilder
    private func row(for item: CoachItem) -> some View {
        switch item.kind {
        case .person:
            CoachPersonBubble(text: item.text)
        case .maria:
            CoachAnswerRow(text: item.text, showsAvatar: presence.showsFigure)
        case .safety:
            CoachSafetyCard(notice: item.notice ?? .emergency,
                            canAskAnyway: item.notice == .emergency && item.askedAnyway != true
                                && item.id == model.items.last?.id && canSend && !model.isWorking) {
                model.askAnyway(item.id, ai: app.ai)
            }
        case .care:
            CoachCareCard()
        case .proposal:
            CoachProposalCard(item: item) {
                accept(item)
            } onDecline: {
                model.answer(item.id, accepted: false)
            }
        }
    }

    /// What follows a finished turn: a quiet line, "Continue", or the error with the one action that helps.
    @ViewBuilder
    private var afterTurn: some View {
        if let info = model.info {
            Text(verbatim: info)
                .font(.footnote)
                .foregroundStyle(Tone.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        if model.canContinue {
            Button(tr("Continue", "Weiter")) { model.continueAnswer(ai: app.ai) }
                .buttonStyle(.secondaryAction)
                .disabled(!canSend)
        }
        if let error = model.error {
            CoachErrorCard(error: error) {
                model.retry(ai: app.ai)
            } onSettings: {
                app.openSettings(.coach)
            } onNewChat: {
                confirmNewChat = true
            }
        }
    }

    /// The kit's next setup step (key → consent → model), with the offer to take over another Binisoft app's key.
    private var setup: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            if sisterKeyFound && !app.ai.hasKey {
                CoachKeyImportCard(service: app.ai) { sisterKeyFound = false }
            }
            AISetupView(service: app.ai, appName: "Maria", sent: CoachConsent.sent, notSent: CoachConsent.notSent)
            if app.ai.readiness == .needsKey || app.ai.readiness == .needsConsent {
                Text(verbatim: CoachConsent.retention)
                    .font(.footnote)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Input

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: Gap.xs) {
            TextField(tr("Message to Maria", "Nachricht an Maria"),
                      text: Binding(get: { model.input }, set: { model.input = $0 }), axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
                .font(.body)
                .foregroundStyle(Tone.textPrimary)
                .focused($inputFocused)
                .onSubmit(sendInput)
                .disabled(!canType)
                .padding(.horizontal, Gap.m)
                .padding(.vertical, Gap.s)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Tone.surface))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Tone.divider, lineWidth: 1))
                .accessibilityLabel(tr("Message to Maria", "Nachricht an Maria"))

            Button {
                if model.isWorking {
                    model.stop()
                } else {
                    sendInput()
                }
            } label: {
                Image(systemName: model.isWorking ? "stop.fill" : "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Tone.actionForeground)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Tone.actionFill))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!model.isWorking && !canSendInput)
            .opacity(model.isWorking || canSendInput ? 1 : 0.45)
            .accessibilityLabel(model.isWorking ? tr("Stop the answer", "Antwort stoppen") : tr("Send", "Senden"))
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, Gap.page)
        .padding(.vertical, Gap.xs)
        .frame(maxWidth: .infinity)
        .background(Tone.background)
    }

    private func sendInput() {
        guard canSendInput else { return }
        model.send(model.input, ai: app.ai)
    }

    // MARK: Menu

    private var menu: some View {
        Menu {
            Button {
                showsSentLog = true
            } label: {
                Label(tr("What Claude gets", "Was Claude bekommt"), systemImage: "doc.text.magnifyingglass")
            }
            Button {
                app.openSettings(.coach)
            } label: {
                Label(tr("Coach settings", "Coach-Einstellungen"), systemImage: "gearshape")
            }
            Divider()
            Button(role: .destructive) {
                confirmNewChat = true
            } label: {
                Label(tr("New chat", "Neuer Chat"), systemImage: "square.and.pencil")
            }
            .disabled(model.items.isEmpty || model.isDemo)
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel(tr("More", "Mehr"))
    }

    // MARK: Actions

    /// The person confirmed a card: only now does something happen – a practice starts, the journal opens with the
    /// question, a goal or a note is saved.
    private func accept(_ item: CoachItem) {
        guard let proposal = item.proposal else { return }
        switch proposal {
        case .practice(let id, _, _, _):
            guard LibraryService.practice(externalID: id, in: modelContext) != nil else {
                app.show(tr("This practice isn't in your library.", "Diese Übung ist nicht in deiner Bibliothek."))
                return
            }
            model.answer(item.id, accepted: true)
            app.startPractice(externalID: id, context: modelContext)
        case .journalPrompt(let question, _):
            model.answer(item.id, accepted: true)
            MindJournalEditor.pendingQuestion = question
            app.present(.mindWrite(nil))
        case .goal(let title, let why):
            MindStore.shared.addGoal(title: title, why: why)
            model.answer(item.id, accepted: true)
        case .memory(let text):
            MindStore.shared.addMemory(text)
            model.answer(item.id, accepted: true)
        }
    }

    private func refreshSisterKey() {
        guard !app.ai.hasKey, !model.isDemo, !MariaStore.isScreenshotRun else {
            sisterKeyFound = false
            return
        }
        sisterKeyFound = SisterAIKey.find() != nil
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(Pace.ui) {
            proxy.scrollTo(Self.bottomID, anchor: .bottom)
        }
    }
}

// MARK: - Rows

/// "Maria · AI" – above every generated text.
enum CoachLabels {
    static var ai: String { tr("Maria · AI", "Maria · KI") }
}

/// The person's message, trailing.
struct CoachPersonBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: Gap.xxxl)
            Text(verbatim: text)
                .font(.body)
                .foregroundStyle(Tone.actionForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Gap.m)
                .padding(.vertical, Gap.s)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6,
                                           topTrailingRadius: 20, style: .continuous)
                        .fill(Tone.actionFill)
                )
                .contextMenu { CoachCopyButton(text: text) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("You: \(text)", "Du: \(text)"))
    }
}

/// One answer: the avatar, "Maria · AI" and the text (simple Markdown: bold, italics, links).
struct CoachAnswerRow: View {
    let text: String
    let showsAvatar: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Gap.s) {
            if showsAvatar {
                BuddyAvatar(size: 28)
            }
            VStack(alignment: .leading, spacing: Gap.xxs) {
                Text(verbatim: CoachLabels.ai)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Tone.accentText)
                Text(CoachMarkdown.attributed(text))
                    .font(.body)
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Gap.m)
            .padding(.vertical, Gap.s)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 20, bottomTrailingRadius: 20,
                                       topTrailingRadius: 20, style: .continuous)
                    .fill(Tone.surface)
            )
            .contextMenu { CoachCopyButton(text: text) }
            Spacer(minLength: Gap.xl)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The answer while it is written, with what Maria is doing.
struct CoachDraftRow: View {
    let showsAvatar: Bool

    private var model: CoachChatModel { CoachChatModel.shared }

    var body: some View {
        HStack(alignment: .top, spacing: Gap.s) {
            if showsAvatar {
                BuddyAvatar(size: 28)
            }
            VStack(alignment: .leading, spacing: Gap.xs) {
                Text(verbatim: CoachLabels.ai)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Tone.accentText)
                if !model.draft.isEmpty {
                    Text(verbatim: model.draft)
                        .font(.body)
                        .foregroundStyle(Tone.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let activity = model.activity ?? (model.draft.isEmpty ? tr("Maria is thinking …", "Maria denkt nach …") : nil) {
                    HStack(spacing: Gap.xs) {
                        ProgressView()
                            .controlSize(.small)
                        Text(verbatim: activity)
                            .font(.footnote)
                            .foregroundStyle(Tone.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, Gap.m)
            .padding(.vertical, Gap.s)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 20, bottomTrailingRadius: 20,
                                       topTrailingRadius: 20, style: .continuous)
                    .fill(Tone.surface)
            )
            Spacer(minLength: Gap.xl)
        }
    }
}

struct CoachCopyButton: View {
    let text: String

    var body: some View {
        Button {
            Clipboard.copy(text)
        } label: {
            Label(tr("Copy", "Kopieren"), systemImage: "doc.on.doc")
        }
    }
}

/// "Maria is an AI. She doesn't replace therapy. In a crisis: …" with the numbers of the device's region.
struct CoachDisclaimer: View {
    var body: some View {
        let numbers = HelpNumbers(region: Locale.current.region?.identifier)
        Label {
            Text(verbatim: Self.text(numbers))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
                .accessibilityHidden(true)
        }
        .font(.footnote)
        .foregroundStyle(Tone.textSecondary)
    }

    static func text(_ numbers: HelpNumbers) -> String {
        if let crisis = numbers.crisis {
            return tr("Maria is an AI. She doesn't replace therapy. In a crisis: \(crisis) / \(numbers.emergency).",
                      "Maria ist eine KI. Sie ersetzt keine Therapie. In einer Krise: \(crisis) / \(numbers.emergency).")
        }
        return tr("Maria is an AI. She doesn't replace therapy. In an emergency: \(numbers.emergencyText).",
                  "Maria ist eine KI. Sie ersetzt keine Therapie. Im Notfall: \(numbers.emergencyText).")
    }
}

// MARK: - Safety and help

/// Tap-to-call buttons for the crisis line (where one is known) and the emergency number.
struct CoachHelpLinks: View {
    let numbers: HelpNumbers
    var includesCrisisLine = true

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Gap.xs) { links }
            VStack(alignment: .leading, spacing: Gap.xs) { links }
        }
    }

    @ViewBuilder
    private var links: some View {
        if includesCrisisLine, let crisis = numbers.crisis, let url = numbers.crisisURL {
            Link(destination: url) {
                Label(tr("Crisis line \(crisis)", "Krisenhilfe \(crisis)"), systemImage: "phone.fill")
            }
            .buttonStyle(.primaryAction)
        }
        if let url = numbers.emergencyURL {
            let link = Link(destination: url) {
                Label(tr("Emergency \(numbers.emergency)", "Notruf \(numbers.emergency)"), systemImage: "phone.fill")
            }
            // The crisis line comes first where there is one; otherwise the emergency number is the main action.
            if includesCrisisLine && numbers.crisis != nil {
                link.buttonStyle(.secondaryAction)
            } else {
                link.buttonStyle(.primaryAction)
            }
        }
    }
}

/// The fixed answer to an emergency, crisis or medication question – nothing was sent.
struct CoachSafetyCard: View {
    let notice: SafetyNotice
    let canAskAnyway: Bool
    let onAskAnyway: () -> Void

    var body: some View {
        let region = Locale.current.region?.identifier
        VStack(alignment: .leading, spacing: Gap.s) {
            Label {
                Text(verbatim: notice.title)
            } icon: {
                Image(systemName: notice.symbol)
                    .accessibilityHidden(true)
            }
            .font(.headline)
            .foregroundStyle(Tone.textPrimary)
            Text(verbatim: notice.text(region: region))
                .font(.body)
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if notice != .medication {
                CoachHelpLinks(numbers: HelpNumbers(region: region), includesCrisisLine: notice == .crisis)
            }
            if canAskAnyway {
                Button(tr("Not an emergency – ask anyway", "Kein Notfall – trotzdem fragen"), action: onAskAnyway)
                    .buttonStyle(.secondaryAction)
            }
            Text(verbatim: tr("A fixed answer from Maria on this device – nothing was sent.",
                              "Eine feste Antwort von Maria auf diesem Gerät – nichts wurde gesendet."))
                .font(.footnote)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
        .accessibilityElement(children: .contain)
    }
}

/// Help numbers under an answer when the person's message sounded like a hard time.
struct CoachCareCard: View {
    var body: some View {
        let numbers = HelpNumbers(region: Locale.current.region?.identifier)
        VStack(alignment: .leading, spacing: Gap.s) {
            Text(verbatim: numbers.careLine)
                .font(.callout)
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            CoachHelpLinks(numbers: numbers)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Proposals

/// Something Maria suggests. Nothing happens until the person taps; the answer goes to Maria with the next message.
struct CoachProposalCard: View {
    let item: CoachItem
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        if let proposal = item.proposal {
            VStack(alignment: .leading, spacing: Gap.s) {
                HStack(spacing: Gap.xs) {
                    Image(systemName: Self.symbol(proposal))
                        .foregroundStyle(Tone.accentText)
                        .accessibilityHidden(true)
                    Text(verbatim: Self.eyebrow(proposal))
                        .eyebrowStyle()
                        .foregroundStyle(Tone.accentText)
                }
                Text(verbatim: Self.title(proposal))
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let why = Self.why(proposal), !why.isEmpty {
                    Text(verbatim: why)
                        .font(.callout)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch item.answer ?? .open {
                case .open:
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Gap.xs) { buttons(proposal) }
                        VStack(alignment: .leading, spacing: Gap.xs) { buttons(proposal) }
                    }
                    .padding(.top, Gap.xxs)
                case .accepted:
                    CompletionNote(title: Self.done(proposal))
                case .declined:
                    Text(verbatim: tr("Not now", "Nicht jetzt"))
                        .font(.footnote)
                        .foregroundStyle(Tone.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard(padding: Gap.m)
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    private func buttons(_ proposal: MindProposal) -> some View {
        Button(Self.action(proposal), action: onAccept)
            .buttonStyle(.primaryAction)
        Button(tr("Not now", "Nicht jetzt"), action: onDecline)
            .buttonStyle(.secondaryAction)
    }

    static func symbol(_ proposal: MindProposal) -> String {
        switch proposal {
        case .practice: return "play.circle"
        case .journalPrompt: return "square.and.pencil"
        case .goal: return "flag"
        case .memory: return "bookmark"
        }
    }

    static func eyebrow(_ proposal: MindProposal) -> String {
        switch proposal {
        case .practice: return tr("Suggestion · Practice", "Vorschlag · Übung")
        case .journalPrompt: return tr("Suggestion · Journal", "Vorschlag · Tagebuch")
        case .goal: return tr("Suggestion · Goal", "Vorschlag · Ziel")
        case .memory: return tr("Remember this?", "Merken?")
        }
    }

    static func title(_ proposal: MindProposal) -> String {
        switch proposal {
        case .practice(_, let title, let minutes, _):
            return minutes > 0 ? tr("\(title) · \(minutes) min", "\(title) · \(minutes) Min.") : title
        case .journalPrompt(let question, _): return question
        case .goal(let title, _): return title
        case .memory(let text): return text
        }
    }

    static func why(_ proposal: MindProposal) -> String? {
        switch proposal {
        case .practice(_, _, _, let why): return why
        case .journalPrompt(_, let why): return why
        case .goal(_, let why): return why
        case .memory:
            return tr("Maria keeps this note for later chats. You can delete it any time under your base.",
                      "Maria behält diese Notiz für spätere Chats. Du kannst sie jederzeit bei deiner Basis löschen.")
        }
    }

    static func action(_ proposal: MindProposal) -> String {
        switch proposal {
        case .practice: return tr("Start", "Starten")
        case .journalPrompt: return tr("Write now", "Jetzt schreiben")
        case .goal: return tr("Add goal", "Ziel hinzufügen")
        case .memory: return tr("Remember", "Merken")
        }
    }

    static func done(_ proposal: MindProposal) -> String {
        switch proposal {
        case .practice: return tr("Started", "Gestartet")
        case .journalPrompt: return tr("Opened in your journal", "Im Tagebuch geöffnet")
        case .goal: return tr("Goal added", "Ziel hinzugefügt")
        case .memory: return tr("Maria will remember it", "Maria merkt es sich")
        }
    }
}

// MARK: - Errors

/// A failed turn: Maria's own words for what happened and the one action that helps.
struct CoachErrorCard: View {
    let error: AIError
    let onRetry: () -> Void
    let onSettings: () -> Void
    let onNewChat: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            Label {
                Text(verbatim: CoachErrorText.title(error))
            } icon: {
                Image(systemName: "exclamationmark.bubble")
                    .accessibilityHidden(true)
            }
            .font(.headline)
            .foregroundStyle(Tone.warningText)
            Text(verbatim: CoachErrorText.message(error))
                .font(.callout)
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            action
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var action: some View {
        switch CoachErrorText.action(error) {
        case .retry:
            Button(tr("Try again", "Noch einmal versuchen"), action: onRetry)
                .buttonStyle(.primaryAction)
        case .openSettings, .chooseModel:
            Button(tr("Open coach settings", "Coach-Einstellungen öffnen"), action: onSettings)
                .buttonStyle(.secondaryAction)
        case .openConsole:
            Link(tr("Open the Claude Console", "Claude Console öffnen"),
                 destination: error == .spendLimitReached ? AIConsoleLinks.spendLimits : AIConsoleLinks.billing)
                .buttonStyle(.secondaryAction)
        case .newChat:
            Button(tr("New chat", "Neuer Chat"), action: onNewChat)
                .buttonStyle(.secondaryAction)
        case .none:
            EmptyView()
        }
    }
}

/// The kit's error texts are English only; the chat says it in the app language.
enum CoachErrorText {
    static func title(_ error: AIError) -> String {
        switch error {
        case .noKey: return tr("No API key yet", "Noch kein Schlüssel")
        case .noModel: return tr("Choose a model", "Wähl ein Modell")
        case .noConsent: return tr("Sending is off", "Senden ist aus")
        case .invalidKey: return tr("The key doesn't work", "Der Schlüssel passt nicht")
        case .noCredit: return tr("No credit left", "Kein Guthaben mehr")
        case .spendLimitReached: return tr("Monthly limit reached", "Monatslimit erreicht")
        case .permissionDenied: return tr("Not allowed for this key", "Für diesen Schlüssel nicht erlaubt")
        case .rateLimited: return tr("Too many requests", "Zu viele Anfragen")
        case .overloaded: return tr("Claude is busy", "Claude ist gerade ausgelastet")
        case .server: return tr("Claude had a problem", "Claude hatte ein Problem")
        case .badModel: return tr("Model not available", "Modell nicht verfügbar")
        case .requestTooLarge: return tr("Too much at once", "Zu viel auf einmal")
        case .contextTooLong: return tr("This chat got long", "Der Chat ist lang geworden")
        case .refused: return tr("Maria can't help with that", "Dabei kann Maria nicht helfen")
        case .badRequest: return tr("The request didn't work", "Die Anfrage hat nicht geklappt")
        case .offline: return tr("You're offline", "Du bist offline")
        case .connectionLost: return tr("Connection lost", "Verbindung unterbrochen")
        case .timedOut: return tr("No answer in time", "Keine Antwort rechtzeitig")
        case .badResponse: return tr("Unreadable answer", "Antwort nicht lesbar")
        case .busy: return tr("Maria is still answering", "Maria antwortet noch")
        case .transport: return tr("Network problem", "Netzwerkproblem")
        }
    }

    static func message(_ error: AIError) -> String {
        switch error {
        case .noKey:
            return tr("Add your Anthropic API key in the coach settings.", "Füg deinen Anthropic-Schlüssel in den Coach-Einstellungen hinzu.")
        case .noModel:
            return tr("Pick the model Maria should use in the coach settings.", "Wähl in den Coach-Einstellungen das Modell, das Maria nutzen soll.")
        case .noConsent:
            return tr("Nothing is sent until you allow it in the coach settings.", "Nichts wird gesendet, bis du es in den Coach-Einstellungen erlaubst.")
        case .invalidKey:
            return tr("Anthropic didn't accept the key. Check it in the coach settings or create a new one in the Claude Console.",
                      "Anthropic hat den Schlüssel nicht angenommen. Prüf ihn in den Coach-Einstellungen oder leg in der Claude Console einen neuen an.")
        case .noCredit:
            return tr("Your Claude Console account has no credit left. Add credit under Billing, then try again.",
                      "Dein Konto in der Claude Console hat kein Guthaben mehr. Lade es unter Billing auf und versuch es dann noch einmal.")
        case .spendLimitReached:
            return tr("Your account reached its monthly spend limit. Raise it in the Claude Console or wait until next month.",
                      "Dein Konto hat sein monatliches Ausgabenlimit erreicht. Heb es in der Claude Console an oder warte bis zum nächsten Monat.")
        case .permissionDenied:
            return tr("This key isn't allowed to do that. Check the key's workspace in the Claude Console.",
                      "Dieser Schlüssel darf das nicht. Prüf den Workspace des Schlüssels in der Claude Console.")
        case .rateLimited(let retryAfter):
            if let retryAfter, retryAfter >= 1 {
                let seconds = Int(retryAfter.rounded(.up))
                return tr("Anthropic asks for a short pause. Try again in about \(seconds) seconds.",
                          "Anthropic bittet um eine kurze Pause. Versuch es in etwa \(seconds) Sekunden noch einmal.")
            }
            return tr("Anthropic asks for a short pause. Try again shortly.", "Anthropic bittet um eine kurze Pause. Versuch es gleich noch einmal.")
        case .overloaded:
            return tr("Claude is very busy right now. Try again in a minute – your message is kept.",
                      "Claude hat gerade sehr viel zu tun. Versuch es in einer Minute noch einmal – deine Nachricht bleibt da.")
        case .server:
            return tr("Something went wrong at Anthropic. Try again in a minute – your message is kept.",
                      "Bei Anthropic ist etwas schiefgegangen. Versuch es in einer Minute noch einmal – deine Nachricht bleibt da.")
        case .badModel:
            return tr("The chosen model isn't available for your key any more. Pick another one in the coach settings.",
                      "Das gewählte Modell gibt es für deinen Schlüssel nicht mehr. Wähl in den Coach-Einstellungen ein anderes.")
        case .requestTooLarge:
            return tr("That was too much for one message. Try a shorter one.", "Das war zu viel für eine Nachricht. Versuch es kürzer.")
        case .contextTooLong:
            return tr("Maria goes on with a short summary of this chat. Just send your message again.",
                      "Maria macht mit einer kurzen Zusammenfassung dieses Chats weiter. Schick deine Nachricht einfach noch einmal.")
        case .refused:
            return tr("Claude doesn't answer this. Try asking in a different way.", "Claude beantwortet das nicht. Versuch es anders zu fragen.")
        case .badRequest:
            return tr("Anthropic couldn't process this. Try again; if it keeps happening, start a new chat.",
                      "Anthropic konnte das nicht verarbeiten. Versuch es noch einmal; wenn es wieder passiert, beginn einen neuen Chat.")
        case .offline:
            return tr("There's no internet connection. Your message is kept – send it again when you're online.",
                      "Es gibt gerade keine Internetverbindung. Deine Nachricht bleibt da – schick sie noch einmal, wenn du online bist.")
        case .connectionLost:
            return tr("The connection broke during the answer. Try again – your message is kept.",
                      "Die Verbindung ist während der Antwort abgerissen. Versuch es noch einmal – deine Nachricht bleibt da.")
        case .timedOut:
            return tr("Claude took too long. Try again – your message is kept.",
                      "Claude hat zu lange gebraucht. Versuch es noch einmal – deine Nachricht bleibt da.")
        case .badResponse:
            return tr("The answer couldn't be read. Try again.", "Die Antwort ließ sich nicht lesen. Versuch es noch einmal.")
        case .busy:
            return tr("Wait until the current answer is finished.", "Warte, bis die aktuelle Antwort fertig ist.")
        case .transport:
            return tr("The message couldn't be sent. Check the connection and try again.",
                      "Die Nachricht ließ sich nicht senden. Prüf die Verbindung und versuch es noch einmal.")
        }
    }

    /// The kit's action, except for a full chat: Maria goes on with a recap, so sending again is the way.
    static func action(_ error: AIError) -> AIError.Action {
        error == .contextTooLong ? .retry : error.action
    }
}

// MARK: - Helpers

enum CoachMarkdown {
    /// Inline Markdown (bold, italics, links) with the line breaks kept; plain text when it doesn't parse.
    static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// Chips that wrap onto the next line.
struct CoachChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width).frames
        for (index, subview) in subviews.enumerated() where index < frames.count {
            let frame = frames[index]
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, CGSize(width: usedWidth, height: y + rowHeight))
    }
}

private extension View {
    /// The chat gets the whole height on the iPhone; the Mac has no tab bar.
    @ViewBuilder
    func coachHidesTabBar() -> some View {
        #if os(iOS)
        toolbar(.hidden, for: .tabBar)
        #else
        self
        #endif
    }
}
