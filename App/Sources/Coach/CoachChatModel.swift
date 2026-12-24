import Foundation
import Observation
import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

// The chat with Maria, the AI coach: what the person sees (items), what the model keeps (the kit's append-only
// history), the safety notices that answer before anything is sent, and the proposal cards the person confirms.
// iPhone and Mac only. Everything is kept in one device-only file, `MindStore.folder/coach-chat.json`:
//
//     { "v": 1, "prompt": "<prompt version>|<tool names>", "items": [CoachItem], "history": [AIMessage],
//       "notes": [String]?, "recap": String? }
//
// `notes` are the answers to proposal cards that go with the next message, `recap` seeds a fresh conversation.

/// One row of the chat as the person sees it.
struct CoachItem: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        /// What the person wrote (shown as typed; what is sent passes `PrivacyFilter` first).
        case person
        /// An answer – generated text, labelled "Maria · AI".
        case maria
        /// A fixed notice with help numbers for an emergency, crisis or medication question. Nothing was sent.
        case safety
        /// Help numbers under an answer when the person's message sounded like a hard time.
        case care
        /// Something Maria suggests; nothing happens until the person taps.
        case proposal
    }

    enum Answer: String, Codable {
        case open, accepted, declined
    }

    var id: UUID
    var date: Date
    var kind: Kind
    /// Person and Maria: the text. Safety: the person's question (sent only after "Not an emergency – ask anyway").
    var text: String
    var notice: SafetyNotice?
    var proposal: MindProposal?
    var answer: Answer?
    /// Safety notice for an emergency: the person said it isn't one and asked anyway.
    var askedAnyway: Bool?

    init(kind: Kind, text: String = "", notice: SafetyNotice? = nil, proposal: MindProposal? = nil,
         answer: Answer? = nil, date: Date = Date()) {
        id = UUID()
        self.date = date
        self.kind = kind
        self.text = text
        self.notice = notice
        self.proposal = proposal
        self.answer = answer
    }
}

/// The snapshot the coach's tools read. Refreshed on the main actor before each turn; the tools run inside the
/// kit's conversation actor, so reads and writes go through a lock.
final class CoachSnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: MindCoachSnapshot

    init(_ snapshot: MindCoachSnapshot = MindCoachSnapshot(today: MindDays.day(Date()))) {
        stored = snapshot
    }

    var value: MindCoachSnapshot {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }
}

/// `MindCoachTools` wrapped for the kit: read tools run side by side, proposal tools one after another and hand
/// their proposal to the chat. Every tool result passes `PrivacyFilter` before it goes out.
enum CoachToolbox {
    static func make(box: CoachSnapshotBox, names: [String],
                     onProposal: @escaping @Sendable (MindProposal) async -> Void) -> AIToolList {
        let tools: [any AITool] = MindCoachTools.specs.map { spec -> any AITool in
            AIFunctionTool(name: spec.name, description: spec.description,
                           inputSchema: (try? AIJSON.parse(spec.schemaJSON)) ?? .emptyObject,
                           runsConcurrently: !spec.isProposal) { call in
                switch MindCoachTools.run(name: spec.name, inputJSON: call.input.jsonString, snapshot: box.value) {
                case .text(let text):
                    return .text(PrivacyFilter.scrub(text, names: names))
                case .proposal(let proposal, let reply):
                    await onProposal(proposal)
                    return .text(PrivacyFilter.scrub(reply, names: names))
                case .failure(let message):
                    return .error(message)
                }
            }
        }
        return AIToolList(tools)
    }
}

/// The coach chat (one per app). The view passes the app's `AIService` into every call that sends.
@MainActor
@Observable
final class CoachChatModel {
    static let shared = CoachChatModel()

    /// A longer history starts a fresh conversation seeded with a recap (cost and context stay small).
    static let maxHistoryMessages = 60
    static let maxHistoryBytes = 150_000
    /// Rows kept in the file.
    static let maxItems = 400
    /// Exchanges that go into the recap of a fresh conversation.
    static let recapExchanges = 6
    /// The context line that goes with "Not an emergency – ask anyway".
    static let notEmergencyLine = "The person says this is not an emergency."

    private(set) var items: [CoachItem] = []
    /// The answer while it streams in.
    private(set) var draft = ""
    /// What Maria is doing right now ("Maria looks at your data …"); nil when there is nothing to say.
    private(set) var activity: String?
    private(set) var isWorking = false
    /// Why the last turn failed (shown as a card with the one action that helps).
    private(set) var error: AIError?
    /// A quiet line after a turn that ended early (stopped, cut off).
    private(set) var info: String?
    /// The answer was cut off or paused – "Continue" makes sense.
    private(set) var canContinue = false
    private(set) var isLoaded = false
    /// Screenshot runs: the demo transcript; nothing is read, written or sent.
    private(set) var isDemo = false
    /// Screenshot runs: the empty demo that shows the chat before setup (`coach-setup`).
    private(set) var isDemoSetup = false
    /// The text field. Kept here so a message that wasn't answered comes back into it.
    var input = ""

    private enum RetryMode {
        /// Send the text in the field again.
        case resend
        /// Send the question of this emergency notice again ("Not an emergency – ask anyway").
        case askAnyway(UUID)
        /// The turn stopped after tool results: let the model go on from there.
        case resume
        /// The turn stopped after part of an answer: ask for the rest.
        case proceed
    }

    private enum TurnKind {
        case message(text: String, extraContext: [String], personID: UUID?, safetyID: UUID?)
        case resume
        case proceed
    }

    @ObservationIgnored private var history: [AIMessage] = []
    @ObservationIgnored private var historyBytes = 0
    @ObservationIgnored private var pendingNotes: [String] = []
    @ObservationIgnored private var pendingRecap: String?
    @ObservationIgnored private var conversation: AIConversation?
    @ObservationIgnored private var turn = UUID()
    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private var retryMode = RetryMode.resend
    /// False while a file exists that couldn't be read: it is never overwritten.
    @ObservationIgnored private var canWrite = true
    @ObservationIgnored private var deleteObserver: NSObjectProtocol?
    private let snapshot = CoachSnapshotBox()

    private init() {
        // "Delete all Mind data" removes the chat file; the chat in memory goes with it.
        deleteObserver = NotificationCenter.default.addObserver(forName: MindStore.didDeleteAll, object: nil, queue: .main) { _ in
            Task { @MainActor in CoachChatModel.shared.forget() }
        }
    }

    var isEmpty: Bool { items.isEmpty }

    // MARK: Files

    private var fileURL: URL { MindStore.folder.appendingPathComponent(MindStore.chatFileName) }
    private var asideURL: URL { MindStore.folder.appendingPathComponent("coach-chat-unreadable.json") }

    /// The instructions and tools the saved history was made with. When an update changes them, the chat goes on
    /// with a recap instead of the old history.
    private static var promptSignature: String {
        "\(MindCoachPrompt.version)|" + MindCoachTools.specs.map(\.name).joined(separator: ",")
    }

    /// Reads the chat file once. Nothing is written before this ran.
    func load() {
        #if DEBUG
        if MariaStore.isScreenshotRun {
            // The made-up chat (or the empty first-use state) – nothing is read, written or sent.
            let wanted = MindDemo.coachEmpty ? [] : MindDemo.coachTranscript
            if !isDemo || items.map(\.text) != wanted.map(\.text) {
                items = wanted.map { CoachItem(kind: $0.fromPerson ? .person : .maria, text: $0.text) }
            }
            isDemo = true
            isDemoSetup = MindDemo.coachEmpty
            canWrite = false
            isLoaded = true
            return
        }
        #endif
        guard !isLoaded else { return }
        isLoaded = true
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let data = try? Data(contentsOf: url) else {
            // There, but not readable right now: never write over it.
            canWrite = false
            return
        }
        guard let file = try? JSONDecoder().decode(CoachChatFile.self, from: data) else {
            // Broken beyond the single records: keep it aside instead of overwriting it.
            try? FileManager.default.removeItem(at: asideURL)
            try? FileManager.default.moveItem(at: url, to: asideURL)
            canWrite = !FileManager.default.fileExists(atPath: url.path)
            return
        }
        items = file.items
        pendingNotes = file.notes ?? []
        pendingRecap = file.recap
        if file.prompt == Self.promptSignature, file.historyIsComplete {
            history = file.history
            measureHistory()
        } else {
            rotate()
        }
    }

    private func save() {
        guard isLoaded, canWrite, !isDemo else { return }
        measureHistory()
        let file = CoachChatFile(prompt: Self.promptSignature, items: Array(items.suffix(Self.maxItems)), history: history,
                                 notes: pendingNotes.isEmpty ? nil : pendingNotes, recap: pendingRecap)
        do {
            let data = try JSONEncoder().encode(file)
            try FileManager.default.createDirectory(at: MindStore.folder, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: MindStore.writeOptions)
        } catch {
            print("[Maria] Coach chat: could not save (\(type(of: error)))")
        }
    }

    private func measureHistory() {
        historyBytes = (try? JSONEncoder().encode(history).count) ?? 0
    }

    // MARK: Sending

    /// Sends the person's message. Emergency, crisis and medication questions get a fixed notice with help numbers
    /// and nothing is sent.
    func send(_ raw: String, ai: AIService) {
        load()
        let text = raw.trimmed
        guard !text.isEmpty, !isWorking, !isDemo else { return }
        if input.trimmed == text { input = "" }
        error = nil
        info = nil
        canContinue = false
        retryMode = .resend
        let person = CoachItem(kind: .person, text: text)
        append(person)
        if let notice = SafetyCheck.notice(for: text) {
            append(CoachItem(kind: .safety, text: text, notice: notice))
            save()
            return
        }
        begin(.message(text: text, extraContext: [], personID: person.id, safetyID: nil), ai: ai)
    }

    /// "Not an emergency – ask anyway" on an emergency notice: the question goes out with a line that says so.
    /// Crisis and medication notices have no such way.
    func askAnyway(_ itemID: UUID, ai: AIService) {
        guard !isWorking, !isDemo, let index = items.firstIndex(where: { $0.id == itemID }),
              items[index].notice == .emergency, items[index].askedAnyway != true else { return }
        items[index].askedAnyway = true
        error = nil
        info = nil
        canContinue = false
        retryMode = .resend
        begin(.message(text: items[index].text, extraContext: [Self.notEmergencyLine], personID: nil, safetyID: itemID), ai: ai)
    }

    /// "Continue" after a cut-off answer or a paused tool loop. The kit's "please continue" message stays hidden.
    func continueAnswer(ai: AIService) {
        guard !isWorking, !isDemo else { return }
        error = nil
        info = nil
        canContinue = false
        begin(.proceed, ai: ai)
    }

    /// The error card's "Try again".
    func retry(ai: AIService) {
        switch retryMode {
        case .resend:
            send(input, ai: ai)
        case .askAnyway(let itemID):
            askAnyway(itemID, ai: ai)
        case .resume:
            guard !isWorking, !isDemo else { return }
            error = nil
            info = nil
            begin(.resume, ai: ai)
        case .proceed:
            continueAnswer(ai: ai)
        }
    }

    func stop() {
        guard isWorking else { return }
        stopRequested = true
        if let conversation {
            Task { await conversation.cancel() }
        }
    }

    private func begin(_ kind: TurnKind, ai: AIService) {
        isWorking = true
        stopRequested = false
        draft = ""
        activity = tr("Maria is thinking …", "Maria denkt nach …")
        let token = UUID()
        turn = token
        Task { await self.run(kind, ai: ai, token: token) }
    }

    private func run(_ kind: TurnKind, ai: AIService, token: UUID) async {
        // The tools read a fresh snapshot (scores, check-ins, shared journal parts …).
        MindStore.shared.load()
        let fresh = await MindStore.shared.coachSnapshot(context: MariaStore.shared.mainContext)
        guard token == turn else { return }
        snapshot.value = fresh

        var sentText: String?
        var personID: UUID?
        var safetyID: UUID?
        var extraContext: [String] = []
        var again: RetryMode?
        switch kind {
        case .message(let text, let extra, let person, let safety):
            sentText = text
            personID = person
            safetyID = safety
            extraContext = extra
        case .resume:
            again = .resume
        case .proceed:
            again = .proceed
        }
        if stopRequested {
            abort(nil, sentText: sentText, personID: personID, safetyID: safetyID, again: again)
            return
        }
        if sentText != nil, history.count > Self.maxHistoryMessages || historyBytes > Self.maxHistoryBytes {
            rotate()
        }

        let conversation: AIConversation
        do {
            conversation = try await conversationFor(ai)
        } catch let failure as AIError {
            abort(failure, sentText: sentText, personID: personID, safetyID: safetyID, again: again)
            return
        } catch {
            abort(.transport(detail: String(describing: type(of: error))), sentText: sentText, personID: personID,
                  safetyID: safetyID, again: again)
            return
        }
        guard token == turn else { return }

        let events: AsyncStream<AIEvent>
        var sentNotes = 0
        var sentRecap = false
        switch kind {
        case .message(let text, _, _, _):
            let first = await conversation.history.isEmpty
            guard token == turn else { return }
            let notes = pendingNotes
            sentNotes = notes.count
            var context = MindCoachPrompt.contextLines(now: AIPromptContext.now(), style: fresh.profile.style,
                                                       brief: first ? MindCoachPrompt.brief(from: fresh) : nil,
                                                       notes: notes.map { scrub($0) })
            if first, let recap = pendingRecap {
                context.append(scrub(recap))
                sentRecap = true
            }
            context += extraContext
            events = conversation.send(scrub(text), context: context)
        case .resume:
            events = conversation.send([AIJSON]())
        case .proceed:
            events = conversation.continueAnswer()
        }
        await consume(events, conversation: conversation, ai: ai, token: token, sentText: sentText, personID: personID,
                      safetyID: safetyID, again: again, care: sentText.map { SafetyCheck.mayNeedCare($0) } ?? false,
                      sentNotes: sentNotes, sentRecap: sentRecap)
    }

    /// The running conversation (with the current model and depth from Settings), or a new one that continues the
    /// saved history. Throws `.noKey`, `.noConsent` or `.noModel` when the setup isn't finished.
    private func conversationFor(_ ai: AIService) async throws -> AIConversation {
        if let conversation {
            let settings = try ai.conversationSettings(system: MindCoachPrompt.system)
            await conversation.update(from: settings)
            return conversation
        }
        let toolbox = CoachToolbox.make(box: snapshot, names: Self.hiddenNames) { proposal in
            await CoachChatModel.shared.addProposal(proposal)
        }
        let made = try ai.makeConversation(system: MindCoachPrompt.system, toolbox: toolbox, history: history)
        conversation = made
        return made
    }

    private func consume(_ events: AsyncStream<AIEvent>, conversation: AIConversation, ai: AIService, token: UUID,
                         sentText: String?, personID: UUID?, safetyID: UUID?, again: RetryMode?, care: Bool,
                         sentNotes: Int, sentRecap: Bool) async {
        var answerID: UUID?
        for await event in events {
            guard token == turn else { continue }
            switch event {
            case .requestStarted(let round):
                if stopRequested { await conversation.cancel() }
                if round > 1, draft.isEmpty { activity = tr("Maria is thinking …", "Maria denkt nach …") }
            case .answerStarted:
                break
            case .textDelta(let text):
                draft += text
                activity = nil
            case .thinkingDelta:
                if draft.isEmpty { activity = tr("Maria is thinking …", "Maria denkt nach …") }
            case .toolUseStarted(_, let name):
                activity = Self.activity(forTool: name)
            case .blockFinished:
                break
            case .fallback:
                break
            case .retrying(_, _, let discardPartial):
                if discardPartial { draft = "" }
                activity = tr("The connection is slow – Maria tries again …", "Die Verbindung hakt – Maria versucht es noch einmal …")
            case .toolStarted(let call):
                activity = Self.activity(forTool: call.name)
            case .toolFinished:
                break
            case .messageAdded(let message):
                if message.role == .assistant {
                    let text = Self.answerText(message)
                    if !text.isEmpty {
                        if let answerID, let last = items.last, last.id == answerID {
                            items[items.count - 1].text += "\n\n" + text
                        } else {
                            let item = CoachItem(kind: .maria, text: text)
                            answerID = item.id
                            append(item)
                        }
                    }
                    draft = ""
                }
                let current = await conversation.history
                guard token == turn else { continue }
                history = current
                save()
            case .usage:
                break
            case .finished(let result):
                let current = await conversation.history
                guard token == turn else { continue }
                history = current
                finish(result, ai: ai, sentText: sentText, personID: personID, safetyID: safetyID, again: again,
                       care: care && answerID != nil, sentNotes: sentNotes, sentRecap: sentRecap)
            }
        }
        // The kit always ends with `.finished`; should the stream stop without it, the chat doesn't stay busy.
        if token == turn, isWorking {
            isWorking = false
            activity = nil
            draft = ""
            save()
        }
    }

    private func finish(_ result: AITurnResult, ai: AIService, sentText: String?, personID: UUID?, safetyID: UUID?,
                        again: RetryMode?, care: Bool, sentNotes: Int, sentRecap: Bool) {
        isWorking = false
        activity = nil
        draft = ""
        if result.keptUserMessage {
            if sentNotes > 0 { pendingNotes.removeFirst(min(sentNotes, pendingNotes.count)) }
            if sentRecap { pendingRecap = nil }
        } else if let sentText {
            // Nothing of it was answered: the message goes back into the field.
            if let personID {
                items.removeAll { $0.id == personID }
                if input.trimmed.isEmpty { input = sentText }
            }
            if let safetyID, let index = items.firstIndex(where: { $0.id == safetyID }) {
                items[index].askedAnyway = nil
            }
        }
        if care { append(CoachItem(kind: .care)) }

        retryMode = again ?? safetyID.map { RetryMode.askAnyway($0) } ?? .resend
        switch result.ending {
        case .completed:
            Haptics.play(.soft)
            AccessibilityNotification.Announcement(tr("Maria answered.", "Maria hat geantwortet.")).post()
        case .cutOff:
            canContinue = true
            info = tr("The answer got very long and was cut off.", "Die Antwort wurde sehr lang und ist abgeschnitten.")
        case .toolLimit:
            canContinue = true
            info = tr("Maria took many steps for this and paused.", "Maria hat dafür viele Schritte gebraucht und macht eine Pause.")
        case .cancelled:
            info = tr("Stopped.", "Gestoppt.")
        case .refused:
            error = .refused
        case .contextFull:
            error = .contextTooLong
            startOver(sentText: sentText, personID: personID, safetyID: safetyID, kept: result.keptUserMessage)
        case .failed(let failure):
            ai.handle(failure)
            error = failure
            if failure == .contextTooLong {
                startOver(sentText: sentText, personID: personID, safetyID: safetyID, kept: result.keptUserMessage)
            } else if result.keptUserMessage {
                // Part of the turn is in the history: go on from there instead of sending the message twice.
                retryMode = history.last?.role == .user ? .resume : .proceed
            }
        }
        save()
    }

    /// The chat got too long for the model: the next message starts a fresh conversation with a recap, and the
    /// message that didn't fit goes back into the field to be sent again.
    private func startOver(sentText: String?, personID: UUID?, safetyID: UUID?, kept: Bool) {
        if kept, let sentText {
            if let personID {
                items.removeAll { $0.id == personID }
                if input.trimmed.isEmpty { input = sentText }
            }
            if let safetyID, let index = items.firstIndex(where: { $0.id == safetyID }) {
                items[index].askedAnyway = nil
            }
        }
        rotate()
    }

    /// The turn ended before anything was sent.
    private func abort(_ failure: AIError?, sentText: String?, personID: UUID?, safetyID: UUID?, again: RetryMode? = nil) {
        isWorking = false
        activity = nil
        draft = ""
        if let personID {
            items.removeAll { $0.id == personID }
            if let sentText, input.trimmed.isEmpty { input = sentText }
        }
        if let safetyID, let index = items.firstIndex(where: { $0.id == safetyID }) {
            items[index].askedAnyway = nil
        }
        retryMode = again ?? safetyID.map { RetryMode.askAnyway($0) } ?? .resend
        if let failure {
            error = failure
        } else {
            info = tr("Stopped.", "Gestoppt.")
        }
        save()
    }

    /// A proposal tool ran: the card appears in the chat.
    func addProposal(_ proposal: MindProposal) {
        guard isWorking else { return }
        append(CoachItem(kind: .proposal, proposal: proposal, answer: .open))
        save()
    }

    /// The person answered a card (the view has already started, added or saved what it says). The answer goes to
    /// Maria with the next message.
    func answer(_ itemID: UUID, accepted: Bool) {
        guard let index = items.firstIndex(where: { $0.id == itemID }), let proposal = items[index].proposal,
              (items[index].answer ?? .open) == .open else { return }
        items[index].answer = accepted ? .accepted : .declined
        pendingNotes.append(MindCoachTools.note(for: proposal, accepted: accepted))
        save()
    }

    // MARK: New chat

    /// "New chat" / "Delete chat": the visible chat and the model's history go.
    func clearChat() {
        load()
        reset()
        save()
    }

    /// After "Delete all Mind data" (the store removed the file already).
    private func forget() {
        reset()
        try? FileManager.default.removeItem(at: asideURL)
        canWrite = !isDemo
    }

    private func reset() {
        // Events of a turn that is still running are ignored from now on.
        turn = UUID()
        if let conversation {
            Task { await conversation.cancel() }
        }
        conversation = nil
        items = []
        history = []
        historyBytes = 0
        pendingNotes = []
        pendingRecap = nil
        draft = ""
        activity = nil
        isWorking = false
        error = nil
        info = nil
        canContinue = false
        retryMode = .resend
        stopRequested = false
    }

    /// Starts a fresh conversation for the next message, seeded with a plain recap of the last exchanges (no
    /// thinking blocks, no tool calls). The visible chat stays.
    private func rotate() {
        let exchanges = recentExchanges()
        pendingRecap = exchanges.isEmpty ? nil : MindCoachPrompt.recap(exchanges)
        history = []
        historyBytes = 0
        conversation = nil
    }

    private func recentExchanges() -> [(person: String, maria: String)] {
        var pairs: [(person: String, maria: String)] = []
        for item in items {
            switch item.kind {
            case .person:
                pairs.append((person: item.text, maria: ""))
            case .maria:
                if pairs.isEmpty {
                    pairs.append((person: "", maria: item.text))
                } else {
                    let last = pairs.count - 1
                    pairs[last].maria += (pairs[last].maria.isEmpty ? "" : "\n\n") + item.text
                }
            case .safety, .care, .proposal:
                continue
            }
        }
        return Array(pairs.filter { !$0.maria.isEmpty }.suffix(Self.recapExchanges))
    }

    // MARK: Helpers

    private func append(_ item: CoachItem) {
        items.append(item)
        if items.count > Self.maxItems { items.removeFirst(items.count - Self.maxItems) }
    }

    private func scrub(_ text: String) -> String {
        PrivacyFilter.scrub(text, names: Self.hiddenNames)
    }

    /// Names that never go out. The Mac knows the account's full name; the iPhone doesn't.
    private static let hiddenNames: [String] = {
        #if os(macOS)
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !full.isEmpty else { return [] }
        let parts = full.split(separator: " ").map(String.init).filter { $0.count > 2 }
        return ([full] + parts).filter { $0.lowercased() != "maria" }
        #else
        return []
        #endif
    }()

    /// The text blocks of an answer, one paragraph each.
    private static func answerText(_ message: AIMessage) -> String {
        message.content
            .compactMap { $0.blockType == "text" ? $0["text"]?.stringValue : nil }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    private static func activity(forTool name: String) -> String {
        if MindCoachTools.specs.first(where: { $0.name == name })?.isProposal == true {
            return tr("Maria prepares a suggestion …", "Maria bereitet einen Vorschlag vor …")
        }
        return tr("Maria looks at your data …", "Maria schaut in deine Daten …")
    }
}

/// The device-only chat file. Read lossily: one broken row never loses the rest.
private struct CoachChatFile: Codable {
    var v: Int
    var prompt: String?
    var items: [CoachItem]
    var history: [AIMessage]
    var notes: [String]?
    var recap: String?
    /// False when the history couldn't be read (the chat then goes on with a recap).
    var historyIsComplete = true

    enum CodingKeys: String, CodingKey {
        case v, prompt, items, history, notes, recap
    }

    init(prompt: String, items: [CoachItem], history: [AIMessage], notes: [String]?, recap: String?) {
        v = 1
        self.prompt = prompt
        self.items = items
        self.history = history
        self.notes = notes
        self.recap = recap
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        v = (try? container.decode(Int.self, forKey: .v)) ?? 1
        prompt = try? container.decode(String.self, forKey: .prompt)
        items = ((try? container.decode([LossyCoachItem].self, forKey: .items)) ?? []).compactMap(\.item)
        if let history = try? container.decode([AIMessage].self, forKey: .history) {
            self.history = history
        } else {
            history = []
            historyIsComplete = !container.contains(.history)
        }
        notes = try? container.decode([String].self, forKey: .notes)
        recap = try? container.decode(String.self, forKey: .recap)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(v, forKey: .v)
        try container.encodeIfPresent(prompt, forKey: .prompt)
        try container.encode(items, forKey: .items)
        try container.encode(history, forKey: .history)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encodeIfPresent(recap, forKey: .recap)
    }
}

private struct LossyCoachItem: Decodable {
    let item: CoachItem?

    init(from decoder: Decoder) throws {
        item = try? CoachItem(from: decoder)
    }
}
