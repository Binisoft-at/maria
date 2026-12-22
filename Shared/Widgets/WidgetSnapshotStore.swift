import Foundation

/// The widget snapshot in the App Group: `<Group>/Maria/Widgets/snapshot.json` (what the widgets show) and, on the
/// watch, `phone-snapshot.json` (the last one the iPhone sent). Files rather than shared defaults: written
/// atomically, read fresh by the extension every time.
///
/// Without the App Group (unsigned screenshot builds) and on the Mac (no widgets there) it does nothing.
enum WidgetSnapshotStore {
    static let fileName = "snapshot.json"
    static let phoneFileName = "phone-snapshot.json"
    /// The key of the snapshot in WatchConnectivity user info (iPhone → watch).
    static let userInfoKey = "maria.widgetSnapshot"

    /// `<Group>/Maria/Widgets`; the group comes from the target's Info.plist (`SharedAppGroup`).
    static var folder: URL? {
        #if os(macOS)
        return nil
        #else
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SharedAppGroup") as? String,
              !group.isEmpty, !group.contains("$("),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent("Maria", isDirectory: true).appendingPathComponent("Widgets", isDirectory: true)
        #endif
    }

    static func encode(_ snapshot: WidgetSnapshot) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(snapshot)
    }

    static func decode(_ data: Data) -> WidgetSnapshot? {
        try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func read(_ name: String = fileName) -> WidgetSnapshot? {
        guard let url = folder?.appendingPathComponent(name), let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    /// Writes when the content changed (not only `writtenAt`); returns whether it wrote.
    @discardableResult
    static func write(_ snapshot: WidgetSnapshot, to name: String = fileName) -> Bool {
        guard let folder else { return false }
        if let old = read(name), old.sameContent(as: snapshot) { return false }
        guard let data = encode(snapshot) else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Lock Screen widgets and complications refresh while the device is locked.
            #if os(iOS) || os(watchOS)
            try data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: folder.appendingPathComponent(name), options: [.atomic])
            #endif
            return true
        } catch {
            print("[Maria] Widget snapshot: \(error)")
            return false
        }
    }
}

/// The `maria://` links widgets, complications and Live Activities open (routed by `AppModel.handle(url:)` on the
/// iPhone and by the watch app's `.onOpenURL`).
enum MariaDeepLink {
    /// Opens the app on Today – what a done routine opens, so a tap never restarts it ("Again" stays a choice).
    static let today = URL(string: "maria://today")!
    static let routine = URL(string: "maria://routine")!
    static let prayers = URL(string: "maria://prayers")!
    static let incantations = URL(string: "maria://incantations")!
    static let breathe = URL(string: "maria://breathe")!
    static let journal = URL(string: "maria://journal")!
    /// Brings the running session or routine to the front (Live Activities).
    static let now = URL(string: "maria://now")!
    /// The watch's home screen.
    static let watchHome = URL(string: "maria://home")!

    /// A prayer or incantation of your lists (the morning routine is `routine`).
    static func routine(_ id: String) -> URL {
        URL(string: "maria://routine/\(id)") ?? routine
    }

    static func play(_ practiceID: String) -> URL {
        URL(string: "maria://play/\(practiceID)") ?? today
    }

    /// A ritual of the medium widget: start it while it's open today, its list once it's done.
    static func ritual(_ ritual: WidgetSnapshot.Ritual, isPrayer: Bool, on date: Date) -> URL {
        if ritual.streak.isDone(on: date) { return isPrayer ? prayers : incantations }
        return routine(ritual.id)
    }
}
