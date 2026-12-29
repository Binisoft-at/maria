import Foundation
import SwiftUI
import MariaCore
#if os(iOS)
import UIKit
typealias FeedbackImage = UIImage
#else
import AppKit
typealias FeedbackImage = NSImage
#endif

/// Notes from testing the app – what you noticed and pictures of it – collected on this device until you export them:
/// as text to paste into a chat, text and pictures through the share sheet, or one zip file. Device-only JSON and
/// JPEGs in Application Support/TestFeedback: never SwiftData, never iCloud, never on the watch.
@MainActor
@Observable
final class TestFeedbackStore {
    static let shared = TestFeedbackStore()

    /// The notes, newest first.
    private(set) var notes: [TestNote] = []
    /// The note being written: its text, its pictures (already in the folder) and what was open.
    var draftText = ""
    private(set) var draftImages: [String] = []
    private(set) var draftPlace = ""

    /// Screenshot runs: made-up notes in memory, nothing on disk.
    @ObservationIgnored private var isDemo = false
    private let thumbnails = NSCache<NSString, FeedbackImage>()

    /// The floating button (iPhone/iPad): on by default in TestFlight and Debug builds, switchable in Settings › About.
    nonisolated static let bubbleKey = "testFeedback.bubble"

    /// A TestFlight or Debug build.
    nonisolated static var isBetaBuild: Bool {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }

    init() {
        load()
        refreshConnection()
    }

    // MARK: Files

    var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("TestFeedback", isDirectory: true)
    }

    private var listURL: URL { folder.appendingPathComponent("notes.json") }

    func url(of image: String) -> URL { folder.appendingPathComponent(image) }

    private func load() {
        guard let data = try? Data(contentsOf: listURL),
              let saved = try? JSONDecoder().decode([TestNote].self, from: data) else { return }
        notes = saved.sorted { $0.createdAt > $1.createdAt }
        removeStrayImages()
    }

    private func persist() {
        guard !isDemo else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(notes).write(to: listURL, options: .atomic)
        } catch {
            // A note that could not be written stays in memory for this launch.
        }
    }

    /// Pictures of a draft that was never kept (the app ended while writing).
    private func removeStrayImages() {
        let kept = Set(notes.flatMap(\.images))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in files where name.hasSuffix(".jpg") && !kept.contains(name) {
            try? FileManager.default.removeItem(at: url(of: name))
        }
    }

    /// Writes a picture into the folder (at most 1600 points on its long side, JPEG); returns its file name.
    private func store(_ image: FeedbackImage) -> String? {
        guard let data = FeedbackJPEG.data(image) else { return nil }
        let name = UUID().uuidString + ".jpg"
        if isDemo {
            thumbnails.setObject(image, forKey: name as NSString)
            return name
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url(of: name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    /// A small version of a picture for the list.
    func thumbnail(_ name: String) -> FeedbackImage? {
        if let cached = thumbnails.object(forKey: name as NSString) { return cached }
        #if os(iOS)
        guard let full = UIImage(contentsOfFile: url(of: name).path) else { return nil }
        let image = full.preparingThumbnail(of: CGSize(width: full.size.width * 360 / max(1, full.size.height), height: 360)) ?? full
        #else
        guard let image = NSImage(contentsOf: url(of: name)) else { return nil }
        #endif
        thumbnails.setObject(image, forKey: name as NSString)
        return image
    }

    // MARK: Writing a note

    /// Opens a note: a picture of the screen you were on goes in, and what was open.
    func startDraft(with image: FeedbackImage?, place: String) {
        if let image, let name = store(image) { draftImages.append(name) }
        if !place.isEmpty { draftPlace = place }
    }

    /// A picture from Photos or a file.
    func addPicture(_ data: Data) {
        guard let image = FeedbackImage(data: data), let name = store(image) else { return }
        draftImages.append(name)
    }

    func removeFromDraft(_ name: String) {
        draftImages.removeAll { $0 == name }
        deleteImage(name)
    }

    var canSaveDraft: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !draftImages.isEmpty
    }

    /// Keeps the note being written as a new note.
    func saveDraft() {
        let note = TestNote(text: draftText.trimmingCharacters(in: .whitespacesAndNewlines), images: draftImages,
                            place: draftPlace, build: AppConfig.version)
        guard !note.isEmpty else { return }
        notes.insert(note, at: 0)
        draftText = ""
        draftImages = []
        draftPlace = ""
        persist()
    }

    /// Closing the list: a note with text is kept; a picture alone (the capture that opened the list) goes away.
    func closeDraft() {
        if !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            saveDraft()
            return
        }
        for name in draftImages { deleteImage(name) }
        draftImages = []
        draftPlace = ""
    }

    // MARK: Notes

    func note(_ id: UUID) -> TestNote? { notes.first { $0.id == id } }

    func update(_ note: TestNote) {
        guard let i = notes.firstIndex(where: { $0.id == note.id }) else { return }
        for name in Set(notes[i].images).subtracting(note.images) { deleteImage(name) }
        notes[i] = note
        persist()
    }

    func delete(_ ids: Set<UUID>) {
        for note in notes where ids.contains(note.id) {
            for name in note.images { deleteImage(name) }
        }
        notes.removeAll { ids.contains($0.id) }
        persist()
    }

    var exportedCount: Int { notes.filter { $0.exportedAt != nil }.count }
    var newCount: Int { notes.filter { $0.exportedAt == nil }.count }

    func deleteExported() { delete(Set(notes.filter { $0.exportedAt != nil }.map(\.id))) }
    func deleteAll() { delete(Set(notes.map(\.id))) }

    private func deleteImage(_ name: String) {
        thumbnails.removeObject(forKey: name as NSString)
        guard !isDemo else { return }
        try? FileManager.default.removeItem(at: url(of: name))
    }

    // MARK: Export

    /// The notes oldest first, the note being written included.
    private var exportNotes: [TestNote] {
        if canSaveDraft { saveDraft() }
        return notes.sorted { $0.createdAt < $1.createdAt }
    }

    /// The notes as one message (the pictures are named, they come along in the zip file or the share sheet).
    func text() -> String {
        TestFeedbackReport.markdown(exportNotes, device: Self.deviceLine, exportedAt: Date())
    }

    var pictureCount: Int { notes.reduce(0) { $0 + $1.images.count } + draftImages.count }

    func markExported(_ ids: Set<UUID>? = nil) {
        let now = Date()
        for i in notes.indices where notes[i].exportedAt == nil && (ids?.contains(notes[i].id) ?? true) {
            notes[i].exportedAt = now
        }
        persist()
    }

    // MARK: Sending to the test inbox

    /// A send is running (the button shows it and waits).
    private(set) var isSending = false

    /// The test inbox is connected – in this app or in any other Binisoft app (one shared keychain item). The
    /// screenshot shows it connected.
    private(set) var isConnected = false

    func refreshConnection() {
        isConnected = isDemo || TestFeedbackInbox.isConnected
    }

    /// Checks the token with GitHub (the repository has to be private) and keeps it for every Binisoft app.
    func connect(token: String) async throws {
        try await TestFeedbackInbox.connect(token: token)
        refreshConnection()
    }

    /// Forgets the token – in every Binisoft app.
    func disconnect() {
        if !isDemo { TestFeedbackInbox.disconnect() }
        refreshConnection()
    }

    /// What a send takes: the notes not exported yet – or all of them again when every one went out already.
    var sendCount: Int {
        let fresh = newCount + (canSaveDraft ? 1 : 0)
        return fresh > 0 ? fresh : notes.count
    }

    /// Sends the notes (text and pictures) to the test inbox and marks them exported.
    func send() async throws -> TestFeedbackInbox.Sent {
        guard !isSending else { throw CancellationError() }
        let all = exportNotes
        let fresh = all.filter { $0.exportedAt == nil }
        let ordered = fresh.isEmpty ? all : fresh
        guard !ordered.isEmpty else { throw CancellationError() }
        if isDemo { return TestFeedbackInbox.Sent(folder: "maria/demo", commented: true) }
        isSending = true
        defer { isSending = false }
        let text = TestFeedbackReport.markdown(ordered, device: Self.deviceLine, exportedAt: Date())
        var pictures: [(name: String, data: Data)] = []
        for (i, note) in ordered.enumerated() {
            for (j, name) in note.images.enumerated() {
                guard let data = try? Data(contentsOf: url(of: name)) else { continue }
                pictures.append((TestFeedbackReport.imageName(note: i, image: j), data))
            }
        }
        let log = sendLog(notes: ordered.count, pictures: pictures.count)
        do {
            let sent = try await TestFeedbackInbox.send(text: text, pictures: pictures, log: log, noteCount: ordered.count)
            remember("sent notes=\(ordered.count) pictures=\(pictures.count) comment=\(sent.commented ? "yes" : "no")")
            markExported(Set(ordered.map(\.id)))
            return sent
        } catch let failure as TestFeedbackInbox.Failure {
            remember("failed \(failure.logCode)")
            if case .denied = failure { refreshConnection() }
            throw failure
        }
    }

    /// The last sends, for log.txt: counts and status codes only – never a text, a value or the token.
    private static let sendLogKey = "testFeedback.sendLog"

    private func remember(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        var lines = UserDefaults.standard.stringArray(forKey: Self.sendLogKey) ?? []
        lines.append(stamp + " " + line)
        UserDefaults.standard.set(Array(lines.suffix(20)), forKey: Self.sendLogKey)
    }

    private func sendLog(notes: Int, pictures: Int) -> String {
        let earlier = UserDefaults.standard.stringArray(forKey: Self.sendLogKey) ?? []
        return (["Maria test notes v1",
                 "build \(AppConfig.version)",
                 "system \(Self.deviceLine)",
                 "notes \(notes)",
                 "pictures \(pictures)",
                 "earlier sends \(earlier.count)"] + earlier).joined(separator: "\n") + "\n"
    }

    private var exportFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("TestFeedbackExport", isDirectory: true)
    }

    private var exportName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "Maria-Feedback-" + formatter.string(from: Date())
    }

    /// The text and the pictures under the names the text gives them, in a fresh folder.
    private func writeExport() throws -> (folder: URL, text: URL, pictures: [URL]) {
        let fm = FileManager.default
        try? fm.removeItem(at: exportFolder)
        let dir = exportFolder.appendingPathComponent(exportName, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let ordered = exportNotes
        let textURL = dir.appendingPathComponent("feedback.md")
        try Data(TestFeedbackReport.markdown(ordered, device: Self.deviceLine, exportedAt: Date()).utf8).write(to: textURL)
        var pictures: [URL] = []
        for (i, note) in ordered.enumerated() {
            for (j, name) in note.images.enumerated() {
                let target = dir.appendingPathComponent(TestFeedbackReport.imageName(note: i, image: j))
                if isDemo, let image = thumbnails.object(forKey: name as NSString), let data = FeedbackJPEG.data(image) {
                    try data.write(to: target)
                } else if fm.fileExists(atPath: url(of: name).path) {
                    try fm.copyItem(at: url(of: name), to: target)
                } else {
                    continue
                }
                pictures.append(target)
            }
        }
        return (dir, textURL, pictures)
    }

    /// The text file and the pictures, for the share sheet.
    func exportFiles() throws -> (text: URL, pictures: [URL]) {
        let export = try writeExport()
        return (export.text, export.pictures)
    }

    /// One zip file with feedback.md and the pictures.
    func makeArchive() throws -> URL {
        let export = try writeExport()
        let target = exportFolder.appendingPathComponent(export.folder.lastPathComponent + ".zip")
        var coordination: NSError?
        var failure: Error?
        // Reading a folder "for uploading" hands out a zip of it.
        NSFileCoordinator().coordinate(readingItemAt: export.folder, options: .forUploading, error: &coordination) { zip in
            do {
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.copyItem(at: zip, to: target)
            } catch {
                failure = error
            }
        }
        if let coordination { throw coordination }
        if let failure { throw failure }
        return target
    }

    /// "iPhone17,1 · iOS 26.2" – which device the notes come from.
    static var deviceLine: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let version = v.patchVersion > 0 ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" : "\(v.majorVersion).\(v.minorVersion)"
        #if os(iOS)
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let system = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        return "\(machine.isEmpty ? UIDevice.current.model : machine) · \(system) \(version)"
        #else
        return "Mac · macOS \(version)"
        #endif
    }

    // MARK: Screenshot runs

    /// Made-up notes for the screenshot of the list (nothing is written).
    func showDemo() {
        isDemo = true
        let now = Date()
        let sample = FeedbackJPEG.sample()
        var pictures: [String] = []
        if let sample, let name = store(sample) { pictures.append(name) }
        notes = [
            TestNote(createdAt: now.addingTimeInterval(-300), text: tr("The plank frame is full before I feel the goal – could it pulse at the goal?",
                                                                       "Der Plank-Rahmen ist voll, bevor ich das Ziel spüre – könnte er beim Ziel pulsieren?"),
                     images: pictures, place: tr("Routine · Plank", "Routine · Plank"), build: AppConfig.version),
            TestNote(createdAt: now.addingTimeInterval(-3_600), text: tr("Breathing: the second round starts too soon after the hold.",
                                                                         "Atmung: die zweite Runde startet zu früh nach dem Halten."),
                     place: tr("Breathe", "Atmen"), build: AppConfig.version, exportedAt: now.addingTimeInterval(-1_800)),
        ]
        draftText = tr("The watch shows the record dot on the wrong side", "Auf der Uhr sitzt der Rekord-Punkt auf der falschen Seite")
        if let sample, let name = store(sample) { draftImages = [name] }
        refreshConnection()
    }
}

/// Pictures as JPEG, at most 1600 points on the long side – a screenshot stays readable and the export small.
enum FeedbackJPEG {
    static let maxSide: CGFloat = 1600

    static func data(_ image: FeedbackImage) -> Data? {
        #if os(iOS)
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let factor = min(1, maxSide / max(1, max(pixels.width, pixels.height)))
        let size = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return scaled.jpegData(compressionQuality: 0.75)
        #else
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let factor = min(1, maxSide / CGFloat(max(1, max(cg.width, cg.height))))
        let width = max(1, Int((CGFloat(cg.width) * factor).rounded()))
        let height = max(1, Int((CGFloat(cg.height) * factor).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.75])
        #endif
    }

    /// A stand-in picture for the screenshot run: the routine's colours as a phone-shaped card.
    static func sample() -> FeedbackImage? {
        let size = CGSize(width: 390, height: 844)
        #if os(iOS)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor.systemOrange.cgColor, UIColor.systemPink.cgColor, UIColor.systemPurple.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
        }
        #else
        return NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [.systemOrange, .systemPink, .systemPurple])?.draw(in: rect, angle: 45)
            return true
        }
        #endif
    }
}

/// A picture of the screen as it is now (the feedback button left out).
enum TestFeedbackCapture {
    #if os(iOS)
    @MainActor
    static func screen() -> UIImage? {
        guard let scene = TestFeedbackBubble.activeScene else { return nil }
        let windows = scene.windows
            .filter { !$0.isHidden && !($0 is FeedbackBubbleWindow) }
            .sorted { $0.windowLevel.rawValue < $1.windowLevel.rawValue }
        guard let first = windows.first else { return nil }
        let bounds = first.screen.bounds
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            for window in windows {
                window.drawHierarchy(in: window.frame, afterScreenUpdates: false)
            }
        }
    }
    #else
    @MainActor
    static func screen() -> NSImage? {
        // Maria's main window (the notes have a window of their own).
        let main = NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }
        guard let window = main ?? NSApp.mainWindow ?? NSApp.keyWindow,
              let view = window.contentView?.superview ?? window.contentView else { return nil }
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1, let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        view.cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }
    #endif
}

extension AppModel {
    /// What is open, for a test note ("Routine · Plank", "Player · Body Scan", the tab).
    var feedbackPlace: String {
        if isRoutinePresented, let routine {
            return tr("Routine", "Routine") + (routine.currentStep.map { " · " + $0.displayTitle } ?? "")
        }
        if isPlayerPresented, let player { return "Player · " + player.spec.title }
        if let sheet { return tab.title + " · " + sheet.id }
        return tab.title
    }
}
