import Foundation

/// A note from testing the app: what you noticed, with pictures (a capture of the screen, screenshots from Photos).
/// The notes stay on the device (Application Support/TestFeedback – never in iCloud, never on the watch) until you
/// export them: as text to paste into a chat, or as a zip file with the text and the pictures.
public struct TestNote: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var text: String
    /// File names of the pictures in the feedback folder.
    public var images: [String]
    /// What was open when you wrote it ("Morning routine · Plank"); may be empty.
    public var place: String
    /// The app's version and build at the time ("1.1.0 (38)").
    public var build: String
    /// When it was last exported (nil: not yet).
    public var exportedAt: Date?

    public init(id: UUID = UUID(), createdAt: Date = Date(), text: String = "", images: [String] = [], place: String = "",
                build: String = "", exportedAt: Date? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.text = text
        self.images = images
        self.place = place
        self.build = build
        self.exportedAt = exportedAt
    }

    /// Nothing written and no picture.
    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty
    }

    // Every field but the id is optional when read: notes written by an older build still open.
    private enum CodingKeys: String, CodingKey { case id, createdAt, text, images, place, build, exportedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        images = try c.decodeIfPresent([String].self, forKey: .images) ?? []
        place = try c.decodeIfPresent(String.self, forKey: .place) ?? ""
        build = try c.decodeIfPresent(String.self, forKey: .build) ?? ""
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt)
    }
}

/// The notes as one message – written to read as if it was typed into the chat – and the names their pictures get in
/// the export.
public enum TestFeedbackReport {
    /// The name of picture `image` of note `note` (both counted from 0) in the export: "01-1.jpg", "01-2.jpg", "02-1.jpg".
    public static func imageName(note: Int, image: Int, ext: String = "jpg") -> String {
        let n = note + 1
        return "\(n < 10 ? "0" : "")\(n)-\(image + 1).\(ext)"
    }

    /// The notes in the order given, numbered, each with its time, build and place, its text and its pictures' names.
    public static func markdown(_ notes: [TestNote], device: String, exportedAt: Date, timeZone: TimeZone = .current) -> String {
        let pictures = notes.reduce(0) { $0 + $1.images.count }
        var lines: [String] = []
        let count = notes.count == 1 ? tr("1 note", "1 Notiz") : tr("\(notes.count) notes", "\(notes.count) Notizen")
        lines.append(tr("Maria test feedback – \(count)", "Maria Test-Feedback – \(count)"))
        var header = device.isEmpty ? "" : device + " · "
        header += tr("exported ", "exportiert ") + stamp(exportedAt, timeZone: timeZone, withYear: true)
        if pictures > 0 {
            header += " · " + (pictures == 1 ? tr("1 picture", "1 Bild") : tr("\(pictures) pictures", "\(pictures) Bilder"))
        }
        lines.append(header)
        for (i, note) in notes.enumerated() {
            lines.append("")
            var head = "### \(i + 1) · " + stamp(note.createdAt, timeZone: timeZone, withYear: false)
            if !note.build.isEmpty { head += " · Build \(note.build)" }
            if !note.place.isEmpty { head += " · \(note.place)" }
            lines.append(head)
            let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append(text.isEmpty ? tr("(pictures only)", "(nur Bilder)") : text)
            if !note.images.isEmpty {
                let names = note.images.indices.map { imageName(note: i, image: $0) }
                lines.append(tr("Pictures: ", "Bilder: ") + names.joined(separator: ", "))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// "29.12. 09:12" or "29.12.2026 09:12".
    static func stamp(_ date: Date, timeZone: TimeZone, withYear: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = withYear ? "dd.MM.yyyy HH:mm" : "dd.MM. HH:mm"
        return formatter.string(from: date)
    }
}
