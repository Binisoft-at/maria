import Foundation
import Observation
import MariaCore
import BinisoftKit

/// One outgoing chat request as the person can read it: the new user turn (their message with its context lines)
/// or the tool results Maria's tools gave back. Never the system prompt, never headers or the key.
struct SentLogEntry: Identifiable, Equatable, Sendable {
    struct Part: Equatable, Sendable {
        /// The tool whose result this is; nil for the person's turn.
        let tool: String?
        let isError: Bool
        let text: String
    }

    let id: Int
    let date: Date
    let parts: [Part]

    var size: Int { parts.reduce(0) { $0 + $1.text.utf8.count } }
}

/// The coach's transport (`AIService(transport:)`): it sends through the kit's `AIHTTPTransport` and keeps a readable
/// copy of the new part of every chat request for "What Claude gets". In memory only, until the app quits, capped at
/// about 200 KB. The model list request (`send`) carries nothing about the person and isn't recorded. Screenshot runs
/// never reach the network.
final class SentLogTransport: AITransport, @unchecked Sendable {
    static let shared = SentLogTransport()

    /// About 200 KB of text; the oldest entries go first.
    static let capacity = 200_000

    private let base: AIHTTPTransport
    private let lock = NSLock()
    private var entries: [SentLogEntry] = []
    private var size = 0
    private var lastID = 0
    /// The last recorded request (message count and the last message), so a retry isn't listed twice.
    private var lastKey: String?

    init(base: AIHTTPTransport = AIHTTPTransport()) {
        self.base = base
    }

    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        guard !MariaStore.isScreenshotRun else { throw AIError.offline }
        return try await base.send(request)
    }

    func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse {
        guard !MariaStore.isScreenshotRun else { throw AIError.offline }
        record(request.body)
        return try await base.stream(request)
    }

    // MARK: Recording

    /// Reads the request body (the kit's messages request) and keeps its last message when it is the person's turn
    /// or tool results. Assistant messages and the system prompt are left out.
    private func record(_ body: Data?) {
        guard let body, let json = try? AIJSON.parse(body),
              let messages = json["messages"]?.arrayValue, let last = messages.last,
              last["role"]?.stringValue == "user", let blocks = last["content"]?.arrayValue else { return }

        // Tool results only carry the call's id; its name is in the assistant message before.
        var toolNames: [String: String] = [:]
        if messages.count >= 2, let calls = messages[messages.count - 2]["content"]?.arrayValue {
            for call in calls where call.blockType == "tool_use" {
                if let id = call["id"]?.stringValue, let name = call["name"]?.stringValue { toolNames[id] = name }
            }
        }

        var parts: [SentLogEntry.Part] = []
        for block in blocks {
            switch block.blockType ?? "" {
            case "text":
                if let text = block["text"]?.stringValue, !text.isEmpty {
                    parts.append(SentLogEntry.Part(tool: nil, isError: false, text: text))
                }
            case "tool_result":
                let id = block["tool_use_id"]?.stringValue ?? ""
                let content: String
                if let text = block["content"]?.stringValue {
                    content = text
                } else {
                    content = (block["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
                }
                parts.append(SentLogEntry.Part(tool: toolNames[id] ?? "tool", isError: block["is_error"]?.boolValue == true,
                                               text: content))
            default:
                // Maria sends no images or other blocks.
                continue
            }
        }
        guard !parts.isEmpty else { return }
        let key = "\(messages.count)|\(last.jsonString.hashValue)"

        lock.lock()
        guard key != lastKey else {
            lock.unlock()
            return
        }
        lastKey = key
        lastID += 1
        let entry = SentLogEntry(id: lastID, date: Date(), parts: parts)
        entries.append(entry)
        size += entry.size
        while size > Self.capacity, entries.count > 1 {
            size -= entries.removeFirst().size
        }
        let snapshot = entries
        let sequence = lastID
        lock.unlock()

        Task { @MainActor in
            CoachSentLog.shared.apply(snapshot, sequence: sequence)
        }
    }
}

/// The readable copy of what went out, for SwiftUI ("What Claude gets"). Filled by `SentLogTransport`.
@MainActor
@Observable
final class CoachSentLog {
    static let shared = CoachSentLog()

    /// Oldest first.
    private(set) var entries: [SentLogEntry] = []
    @ObservationIgnored private var applied = 0

    private init() {}

    func apply(_ entries: [SentLogEntry], sequence: Int) {
        // Updates can arrive out of order; only a newer list replaces the shown one.
        guard sequence > applied else { return }
        applied = sequence
        self.entries = entries
    }

    var isEmpty: Bool { entries.isEmpty }

    /// The heading above a tool result.
    static func label(for part: SentLogEntry.Part) -> String? {
        guard let tool = part.tool else { return nil }
        return part.isError
            ? tr("Error from the tool \u{201C}\(tool)\u{201D}", "Fehler des Werkzeugs \u{201E}\(tool)\u{201C}")
            : tr("Answer of the tool \u{201C}\(tool)\u{201D}", "Antwort des Werkzeugs \u{201E}\(tool)\u{201C}")
    }

    /// Everything as plain text, oldest first (for copying).
    var plainText: String {
        entries.map { entry in
            var lines = [entry.date.formatted(date: .abbreviated, time: .standard)]
            for part in entry.parts {
                if let label = Self.label(for: part) { lines.append(label + ":") }
                lines.append(part.text)
            }
            return lines.joined(separator: "\n")
        }
        .joined(separator: "\n\n")
    }
}
