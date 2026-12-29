import Foundation
import MariaCore
#if os(iOS)
import UIKit
#endif

/// "Send to the test inbox": the collected notes go to the private repository all Binisoft apps share for test notes
/// (rules: README.md of Binisoft-at/test-notes, version 1).
///
/// - One send is one commit on the branch `inbox-maria`: `maria/<yyyy-MM-dd-HHmmss>/notes.md`, the pictures and
///   `log.txt`, then one comment on the open pull request of that branch – the coding chat follows it and gets the
///   notes as a message. Without that pull request the commit alone is the send.
/// - Before every send GitHub is asked whether the repository is private; if not, nothing goes out.
/// - Repository and token are one keychain item for all Binisoft apps (service `at.binisoft.test-notes`, account
///   `github`, shared group, synchronizable): connected in one app, connected in all; disconnecting works the same.
enum TestFeedbackInbox {
    static let app = "maria"
    static let branch = "inbox-maria"
    static let defaultRepository = "Binisoft-at/test-notes"
    private static let keychainService = "at.binisoft.test-notes"
    private static let keychainAccount = "github"

    struct Connection: Codable, Sendable {
        let repository: String
        let token: String
    }

    static var connection: Connection? {
        guard let json = Keychain.sharedItem(service: keychainService, account: keychainAccount),
              let value = try? JSONDecoder().decode(Connection.self, from: Data(json.utf8)),
              value.repository.split(separator: "/").count == 2, !value.token.isEmpty else { return nil }
        return value
    }

    static var isConnected: Bool { connection != nil }

    /// Checks the token against the repository (it has to answer, and to be private) and keeps both for every
    /// Binisoft app.
    static func connect(token: String, repository: String = defaultRepository) async throws {
        let value = Connection(repository: repository.trimmingCharacters(in: .whitespacesAndNewlines),
                               token: token.trimmingCharacters(in: .whitespacesAndNewlines))
        guard value.repository.split(separator: "/").count == 2, !value.token.isEmpty else { throw Failure.notConnected }
        let found = try await GitHubAPI(connection: value).repository()
        guard found.private else { throw Failure.notPrivate }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let json = String(decoding: try encoder.encode(value), as: UTF8.self)
        guard Keychain.setSharedItem(json, service: keychainService, account: keychainAccount) else { throw Failure.keychain }
    }

    /// Forgets repository and token – in every Binisoft app.
    static func disconnect() {
        Keychain.deleteSharedItem(service: keychainService, account: keychainAccount)
    }

    struct Sent: Sendable {
        /// The folder in the repository, e.g. "maria/2026-12-29-093212".
        let folder: String
        /// The comment on the pull request went out too (that is what reaches the chat).
        let commented: Bool
    }

    enum Failure: LocalizedError {
        case notConnected
        case notPrivate
        case keychain
        case denied
        case notFound
        case server(Int, String)
        case offline(String)

        var errorDescription: String? {
            switch self {
            case .notConnected:
                return tr("The test inbox isn't connected.", "Das Test-Postfach ist nicht verbunden.")
            case .notPrivate:
                return tr("GitHub says the repository isn't private – nothing was sent.",
                          "GitHub sagt, das Repository ist nicht privat – es wurde nichts gesendet.")
            case .keychain:
                return tr("The keychain didn't take the token.", "Der Schlüsselbund hat den Token nicht angenommen.")
            case .denied:
                return tr("GitHub refused the token (expired, or without access to the repository). The notes stay here.",
                          "GitHub hat den Token abgelehnt (abgelaufen oder ohne Zugriff aufs Repository). Die Notizen bleiben hier.")
            case .notFound:
                return tr("The token doesn't reach the repository. The notes stay here.",
                          "Mit diesem Token ist das Repository nicht erreichbar. Die Notizen bleiben hier.")
            case .server(let status, let message):
                return tr("GitHub answered \(status): \(message). The notes stay here.",
                          "GitHub antwortete \(status): \(message). Die Notizen bleiben hier.")
            case .offline(let message):
                return tr("No connection (\(message)). The notes stay here – try again later.",
                          "Keine Verbindung (\(message)). Die Notizen bleiben hier – versuch es später noch einmal.")
            }
        }

        /// For log.txt: a status code or a word, never a text.
        var logCode: String {
            switch self {
            case .notConnected: return "not-connected"
            case .notPrivate: return "not-private"
            case .keychain: return "keychain"
            case .denied: return "401/403"
            case .notFound: return "404/409"
            case .server(let status, _): return String(status)
            case .offline: return "offline"
            }
        }
    }

    /// Sends notes.md (`text`), the pictures under the names the text gives them and `log`. A send that crosses
    /// another one (two devices at the same moment) starts again on top of it once.
    @MainActor
    static func send(text: String, pictures: [(name: String, data: Data)], log: String, noteCount: Int) async throws -> Sent {
        guard let connection else { throw Failure.notConnected }
        let api = GitHubAPI(connection: connection)
        #if os(iOS)
        // Leaving the app right after tapping still finishes the send.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Test notes", expirationHandler: nil)
        defer { UIApplication.shared.endBackgroundTask(background) }
        #endif

        let repository = try await api.repository()
        guard repository.private else { throw Failure.notPrivate }
        try await api.ensureBranch(from: repository.defaultBranch)

        let folder = app + "/" + folderName()
        var entries: [TreeEntry] = []
        let textBlob = try await api.blob(Data(text.utf8))
        entries.append(TreeEntry(path: folder + "/notes.md", sha: textBlob))
        for picture in pictures {
            let pictureBlob = try await api.blob(picture.data)
            entries.append(TreeEntry(path: folder + "/" + picture.name, sha: pictureBlob))
        }
        let logBlob = try await api.blob(Data(log.utf8))
        entries.append(TreeEntry(path: folder + "/log.txt", sha: logBlob))
        let message = "Maria: \(noteCount) " + (noteCount == 1 ? "note" : "notes")
            + (pictures.isEmpty ? "" : ", \(pictures.count) " + (pictures.count == 1 ? "picture" : "pictures"))

        for attempt in 0..<2 {
            let head = try await api.head()
            let base = try await api.treeOf(commit: head)
            let tree = try await api.tree(base: base, entries: entries)
            let commit = try await api.commit(message: message, tree: tree, parent: head)
            do {
                try await api.move(to: commit)
                break
            } catch Failure.server(422, _) where attempt == 0 {
                continue
            }
        }

        var commented = false
        if let pull = try? await api.openPullRequest() {
            commented = (try? await api.comment(on: pull, body: comment(text: text, folder: folder))) != nil
        }
        return Sent(folder: folder, commented: commented)
    }

    /// Version 1: the marker line, the text (60,000 characters at most, an invisible character after every "@" so
    /// nobody gets called), then the folder.
    static func comment(text: String, folder: String) -> String {
        let limit = 60_000
        var body = text.count > limit
            ? String(text.prefix(limit)) + "\n\n… (shortened – the whole text is in notes.md)"
            : text
        body = body.replacingOccurrences(of: "@", with: "@\u{200B}")
        return "<!-- binisoft-test-notes v1 app=\(app) -->\n" + body + "\n\n`\(folder)`"
    }

    /// "2026-12-29-093212" (UTC, so every device counts the same way).
    private static func folderName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: Date())
    }
}

// MARK: GitHub REST

private struct TreeEntry: Encodable {
    let path: String
    var mode = "100644"
    var type = "blob"
    let sha: String
}

/// The few calls of the GitHub REST API a send needs (repository, git data, a pull request comment).
private struct GitHubAPI {
    let connection: TestFeedbackInbox.Connection

    struct Repository: Decodable {
        let `private`: Bool
        let defaultBranch: String
    }

    private struct SHA: Decodable { let sha: String }
    private struct Ref: Decodable { let object: SHA }
    private struct Commit: Decodable { let tree: SHA }
    private struct Pull: Decodable { let number: Int }
    private struct Created: Decodable { let id: Int }
    private struct Message: Decodable { let message: String? }

    func repository() async throws -> Repository {
        try await call("GET", "")
    }

    /// `inbox-maria` from the default branch when it isn't there yet.
    func ensureBranch(from base: String) async throws {
        do {
            _ = try await head()
        } catch TestFeedbackInbox.Failure.notFound {
            let start: Ref = try await call("GET", "/git/ref/heads/\(base)")
            struct Body: Encodable { let ref: String; let sha: String }
            let _: Ref = try await call("POST", "/git/refs", Body(ref: "refs/heads/\(TestFeedbackInbox.branch)", sha: start.object.sha))
        }
    }

    func head() async throws -> String {
        let ref: Ref = try await call("GET", "/git/ref/heads/\(TestFeedbackInbox.branch)")
        return ref.object.sha
    }

    func blob(_ data: Data) async throws -> String {
        struct Body: Encodable { let content: String; let encoding: String }
        let answer: SHA = try await call("POST", "/git/blobs", Body(content: data.base64EncodedString(), encoding: "base64"))
        return answer.sha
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
        let owner = connection.repository.split(separator: "/").first.map(String.init) ?? ""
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
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(Answer.self, from: data)
        } catch {
            throw TestFeedbackInbox.Failure.server(200, "unexpected answer")
        }
    }

    private func send(_ method: String, _ path: String, _ body: Data?) async throws -> Data {
        guard let url = URL(string: "https://api.github.com/repos/\(connection.repository)\(path)") else {
            throw TestFeedbackInbox.Failure.notConnected
        }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = method
        request.setValue("Bearer \(connection.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Maria-TestNotes", forHTTPHeaderField: "User-Agent")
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
            throw TestFeedbackInbox.Failure.notFound
        default:
            let message = (try? JSONDecoder().decode(Message.self, from: data))?.message
                ?? HTTPURLResponse.localizedString(forStatusCode: status)
            throw TestFeedbackInbox.Failure.server(status, message)
        }
    }
}
