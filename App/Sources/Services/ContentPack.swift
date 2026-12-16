import Foundation
import MariaCore

/// A file with your own content – prayers and incantation recordings – made for you, never part of the app or its
/// public repository. Open it with Maria (share sheet, Files, Finder) and everything lands where it belongs:
/// prayers in your prayer list (one linked to the morning routine), recordings in your incantation list (one playing
/// in the morning routine). Opening it again updates what is there instead of adding copies.
///
/// Format (JSON, ".mariapack"): `{"format": "maria-pack", "version": 1, "prayers": "== Name ==\n…",
/// "morningPrayer": "Name", "incantations": [{"title": "…", "type": "mp3", "morning": true, "data": "<base64>"}]}`
struct ContentPack: Decodable {
    struct Recording: Decodable {
        var title: String
        /// The file type of the recording ("mp3", "m4a").
        var type: String
        /// Plays in the morning routine's incantation step.
        var morning: Bool?
        var data: Data
    }

    var format: String
    var version: Int
    /// Prayers in the import format ("== Name ==" starts a prayer).
    var prayers: String?
    /// The name of the prayer the morning routine's prayer step uses.
    var morningPrayer: String?
    var incantations: [Recording]?

    static let fileExtension = "mariapack"
    static let formatName = "maria-pack"
    static let supportedVersion = 1

    static func canOpen(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == fileExtension
    }

    struct Summary {
        var prayers = 0
        var incantations = 0

        var message: String {
            var parts: [String] = []
            if prayers > 0 { parts.append(prayers == 1 ? tr("1 prayer", "1 Gebet") : tr("\(prayers) prayers", "\(prayers) Gebete")) }
            if incantations > 0 {
                parts.append(incantations == 1 ? tr("1 incantation", "1 Incantation") : tr("\(incantations) incantations", "\(incantations) Incantations"))
            }
            guard !parts.isEmpty else { return tr("Nothing new in this file.", "In dieser Datei war nichts Neues.") }
            return tr("\(parts.joined(separator: " and ")) imported", "\(parts.joined(separator: " und ")) übernommen")
        }
    }

    enum PackError: LocalizedError {
        case unreadable
        case newerVersion

        var errorDescription: String? {
            switch self {
            case .unreadable: return tr("This file isn’t a Maria file.", "Das ist keine Maria-Datei.")
            case .newerVersion: return tr("This file needs a newer Maria.", "Diese Datei braucht ein neueres Maria.")
            }
        }
    }

    /// What was written to the device before the lists change (off the main thread: the file holds recordings).
    private struct Staged: Sendable {
        var prayers: String
        var morningPrayer: String
        var recordings: [(name: String, title: String, morning: Bool)]
    }

    /// Reads the file and imports everything in it.
    @MainActor
    static func open(_ url: URL) async throws -> Summary {
        defer { removeInboxCopy(url) }
        let staged = try await Task.detached(priority: .userInitiated) { () throws -> Staged in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let pack: ContentPack
            do {
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                pack = try JSONDecoder().decode(ContentPack.self, from: data)
            } catch {
                throw PackError.unreadable
            }
            guard pack.format == ContentPack.formatName else { throw PackError.unreadable }
            guard pack.version <= ContentPack.supportedVersion else { throw PackError.newerVersion }
            var recordings: [(name: String, title: String, morning: Bool)] = []
            for recording in pack.incantations ?? [] where !recording.data.isEmpty {
                let type = recording.type.lowercased().filter { $0.isLetter || $0.isNumber }
                let name = UUID().uuidString + "." + (type.isEmpty ? "mp3" : type)
                try recording.data.write(to: RoutineAudio.url(name), options: .atomic)
                recordings.append((name, recording.title, recording.morning ?? false))
            }
            return Staged(prayers: pack.prayers ?? "", morningPrayer: pack.morningPrayer ?? "", recordings: recordings)
        }.value

        var summary = Summary()
        let found = PrayerText.prayers(from: staged.prayers).filter { !$0.parts.isEmpty }
        if !found.isEmpty {
            let wanted = staged.morningPrayer.trimmingCharacters(in: .whitespacesAndNewlines)
            let link = wanted.isEmpty ? nil : found.firstIndex {
                $0.title.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
            summary.prayers = RoutineStore.shared.importPrayers(found, linkMorning: link).count
        }

        var files: [RoutineAudioFile] = []
        var morningFile: RoutineAudioFile?
        for recording in staged.recordings {
            let seconds = await RoutineAudio.duration(of: RoutineAudio.url(recording.name))
            let file = RoutineAudioFile(id: recording.name, title: recording.title, seconds: seconds)
            files.append(file)
            if recording.morning && morningFile == nil { morningFile = file }
        }
        if !files.isEmpty {
            summary.incantations = RoutineStore.shared.importIncantations(files, morning: morningFile).count
        }
        return summary
    }

    /// "Copy to Maria" puts the file in Documents/Inbox – it's imported now, so it goes.
    private static func removeInboxCopy(_ url: URL) {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true).standardizedFileURL.path
        guard url.standardizedFileURL.path.hasPrefix(inbox + "/") else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
