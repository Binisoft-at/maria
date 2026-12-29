import Foundation
import MariaCore
#if os(iOS)
import UIKit
#endif

/// "Send to the test inbox": the collected notes go to a private GitHub repository. One send is one commit on the
/// branch `inbox` (feedback.md and the pictures in `inbox/<time>-<device>/`), then the text as a comment on the open
/// pull request of that branch – the coding chat that follows the pull request gets it as a message.
///
/// Only TestFlight builds carry the token: the repository secret FEEDBACK_GITHUB_TOKEN, written by
/// scripts/ci/testflight.sh into Config/Feedback.xcconfig (git-ignored) and from there into Info.plist (hex, so the
/// xcconfig never sees "//"). Debug builds and builds without the secret don't offer sending.
enum TestFeedbackInbox {
    static let branch = "inbox"

    struct Config: Sendable {
        let repo: String
        let token: String
    }

    static var config: Config? {
        guard TestFeedbackStore.isBetaBuild,
              let repo = info("MariaFeedbackRepo"), repo.split(separator: "/").count == 2,
              let hex = info("MariaFeedbackToken"), let token = fromHex(hex), !token.isEmpty else { return nil }
        return Config(repo: repo, token: token)
    }

    static var isAvailable: Bool { config != nil }

    struct Sent: Sendable {
        /// The folder in the repository, e.g. "inbox/2026-12-29-0932-iphone-k3fq".
        let folder: String
        /// The comment on the pull request went out too (that is what reaches the chat).
        let commented: Bool
    }

    enum Failure: LocalizedError {
        case notConfigured
        case denied
        case noInbox
        case server(Int, String)
        case offline(String)

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return tr("This build can't send – export the notes as text or a zip file.",
                          "Dieser Build kann nicht senden – exportiere die Notizen als Text oder ZIP-Datei.")
            case .denied:
                return tr("GitHub refused the token (expired or without access to the inbox). The notes stay here.",
                          "GitHub hat den Schlüssel abgelehnt (abgelaufen oder ohne Zugriff aufs Postfach). Die Notizen bleiben hier.")
            case .noInbox:
                return tr("The inbox repository or its branch \"inbox\" wasn't found. The notes stay here.",
                          "Das Postfach-Repository oder sein Zweig „inbox“ wurde nicht gefunden. Die Notizen bleiben hier.")
            case .server(let status, let message):
                return tr("GitHub answered \(status): \(message). The notes stay here.",
                          "GitHub antwortete \(status): \(message). Die Notizen bleiben hier.")
            case .offline(let message):
                return tr("No connection (\(message)). The notes stay here – try again later.",
                          "Keine Verbindung (\(message)). Die Notizen bleiben hier – versuch es später noch einmal.")
            }
        }
    }

    /// Sends feedback.md (`text`) and the pictures, named as the text names them. A send that crosses another one
    /// (two devices at the same moment) starts again on top of it once.
    @MainActor
    static func send(text: String, pictures: [(name: String, data: Data)], noteCount: Int) async throws -> Sent {
        guard let config else { throw Failure.notConfigured }
        let api = GitHubAPI(config: config)
        #if os(iOS)
        // Leaving the app right after tapping still finishes the send.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Test feedback", expirationHandler: nil)
        defer { UIApplication.shared.endBackgroundTask(background) }
        #endif

        let folder = "inbox/" + folderName()
        let textBlob = try await api.blob(Data(text.utf8))
        var entries = [TreeEntry(path: folder + "/feedback.md", sha: textBlob)]
        for picture in pictures {
            let pictureBlob = try await api.blob(picture.data)
            entries.append(TreeEntry(path: folder + "/" + picture.name, sha: pictureBlob))
        }
        let message = "Test feedback: \(noteCount) " + (noteCount == 1 ? "note" : "notes")
            + (pictures.isEmpty ? "" : ", \(pictures.count) " + (pictures.count == 1 ? "picture" : "pictures"))

        var commit = ""
        for attempt in 0..<2 {
            let head = try await api.head()
            let base = try await api.treeOf(commit: head)
            let tree = try await api.tree(base: base, entries: entries)
            commit = try await api.commit(message: message, tree: tree, parent: head)
            do {
                try await api.move(to: commit)
                break
            } catch Failure.server(422, _) where attempt == 0 {
                continue
            }
        }

        var commented = false
        if let pull = try? await api.openPullRequest() {
            let body = comment(text: text, folder: folder, commit: commit, repo: config.repo, pictures: pictures.map(\.name))
            commented = (try? await api.comment(on: pull, body: body)) != nil
        }
        return Sent(folder: folder, commented: commented)
    }

    /// The comment: the text as written, then the pictures (they show on GitHub for whoever can open the inbox).
    private static func comment(text: String, folder: String, commit: String, repo: String, pictures: [String]) -> String {
        let limit = 60_000
        var body = "**Maria test feedback** · `\(folder)`\n\n"
        body += text.count > limit
            ? String(text.prefix(limit)) + "\n\n… (shortened – the whole text is in feedback.md)"
            : text
        if !pictures.isEmpty {
            body += "\n\n" + pictures.map { name in
                "![\(name)](https://github.com/\(repo)/blob/\(commit)/\(folder)/\(name)?raw=true)"
            }.joined(separator: "\n")
        }
        return body
    }

    /// "2026-12-29-0932-iphone-k3fq": when, which kind of device, four letters so two sends never meet.
    private static func folderName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        #if os(iOS)
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #else
        let device = "mac"
        #endif
        let letters = Array("abcdefghijkmnpqrstuvwxyz23456789")
        let suffix = String((0..<4).map { _ in letters.randomElement()! })
        return "\(formatter.string(from: Date()))-\(device)-\(suffix)"
    }

    private static func info(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty, !value.contains("$(") else { return nil }
        return value.trimmingCharacters(in: .whitespaces)
    }

    private static func fromHex(_ hex: String) -> String? {
        let chars = Array(hex.lowercased())
        guard chars.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let byte = UInt8(String(chars[i...i + 1]), radix: 16) else { return nil }
            bytes.append(byte)
            i += 2
        }
        return String(bytes: bytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: GitHub REST

private struct TreeEntry: Encodable {
    let path: String
    var mode = "100644"
    var type = "blob"
    let sha: String
}

/// The few calls of the GitHub REST API one send needs (git data: blob, tree, commit, ref; a pull request comment).
private struct GitHubAPI {
    let config: TestFeedbackInbox.Config

    private struct SHA: Decodable { let sha: String }
    private struct Ref: Decodable { let object: SHA }
    private struct Commit: Decodable { let tree: SHA }
    private struct Pull: Decodable { let number: Int }
    private struct Message: Decodable { let message: String? }
    private struct Created: Decodable { let id: Int }

    func blob(_ data: Data) async throws -> String {
        struct Body: Encodable { let content: String; let encoding: String }
        let answer: SHA = try await call("POST", "/git/blobs", Body(content: data.base64EncodedString(), encoding: "base64"))
        return answer.sha
    }

    func head() async throws -> String {
        let ref: Ref = try await call("GET", "/git/ref/heads/\(TestFeedbackInbox.branch)")
        return ref.object.sha
    }

    func treeOf(commit: String) async throws -> String {
        let answer: Commit = try await call("GET", "/git/commits/\(commit)")
        return answer.tree.sha
    }

    func tree(base: String, entries: [TreeEntry]) async throws -> String {
        struct Body: Encodable { let baseTree: String; let tree: [TreeEntry] }
        let answer: SHA = try await call("POST", "/git/trees", Body(baseTree: base, tree: entries))
        return answer.sha
    }

    func commit(message: String, tree: String, parent: String) async throws -> String {
        struct Body: Encodable { let message: String; let tree: String; let parents: [String] }
        let answer: SHA = try await call("POST", "/git/commits", Body(message: message, tree: tree, parents: [parent]))
        return answer.sha
    }

    func move(to commit: String) async throws {
        struct Body: Encodable { let sha: String; let force: Bool }
        let _: Ref = try await call("PATCH", "/git/refs/heads/\(TestFeedbackInbox.branch)", Body(sha: commit, force: false))
    }

    func openPullRequest() async throws -> Int? {
        let owner = config.repo.split(separator: "/").first.map(String.init) ?? ""
        let pulls: [Pull] = try await call("GET", "/pulls?state=open&head=\(owner):\(TestFeedbackInbox.branch)")
        return pulls.first?.number
    }

    func comment(on pull: Int, body: String) async throws {
        struct Body: Encodable { let body: String }
        let _: Created = try await call("POST", "/issues/\(pull)/comments", Body(body: body))
    }

    // MARK: Plumbing

    private func call<Answer: Decodable>(_ method: String, _ path: String) async throws -> Answer {
        let data = try await send(method, path, nil)
        return try decode(data)
    }

    private func call<Answer: Decodable, Body: Encodable>(_ method: String, _ path: String, _ body: Body) async throws -> Answer {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let data = try await send(method, path, try encoder.encode(body))
        return try decode(data)
    }

    private func decode<Answer: Decodable>(_ data: Data) throws -> Answer {
        do {
            return try JSONDecoder().decode(Answer.self, from: data)
        } catch {
            throw TestFeedbackInbox.Failure.server(200, "unexpected answer")
        }
    }

    private func send(_ method: String, _ path: String, _ body: Data?) async throws -> Data {
        guard let url = URL(string: "https://api.github.com/repos/\(config.repo)\(path)") else {
            throw TestFeedbackInbox.Failure.notConfigured
        }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = method
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Maria-TestFeedback", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw TestFeedbackInbox.Failure.offline(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300:
            return data
        case 401, 403:
            throw TestFeedbackInbox.Failure.denied
        case 404, 409:
            throw TestFeedbackInbox.Failure.noInbox
        default:
            let message = (try? JSONDecoder().decode(Message.self, from: data))?.message ?? HTTPURLResponse.localizedString(forStatusCode: status)
            throw TestFeedbackInbox.Failure.server(status, message)
        }
    }
}
