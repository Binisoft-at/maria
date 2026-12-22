import Foundation
#if canImport(Security)
import Security
#endif

/// The widget snapshot, shared between the app and its widget extension through a keychain access group of this
/// device: `snapshot` (what the widgets show) and, on the watch, `phone-snapshot` (the last one the iPhone sent).
///
/// A keychain group rather than the App Group: keychain groups of the team need nothing set up in the developer
/// portal, while an App Group must be ticked by hand for every new App ID (no API can do that), so CI could never
/// sign the extensions on its own. The snapshot is small (a few KB) and holds no Health data.
///
/// Without the group (unsigned screenshot builds) and on the Mac (no widgets there) it does nothing.
enum WidgetSnapshotStore {
    static let fileName = "snapshot.json"
    static let phoneFileName = "phone-snapshot.json"
    /// The key of the snapshot in WatchConnectivity user info (iPhone → watch).
    static let userInfoKey = "maria.widgetSnapshot"
    private static let service = "maria.widgets"

    /// `<Team>.<app>.widgets` from the target's Info.plist (`MariaWidgetKeychainGroup`), the same in the app, the
    /// watch app and both extensions (each device keeps its own copy – nothing syncs).
    static var keychainGroup: String? {
        #if os(macOS)
        return nil
        #else
        guard let group = Bundle.main.object(forInfoDictionaryKey: "MariaWidgetKeychainGroup") as? String,
              !group.isEmpty, !group.contains("$("), !group.hasPrefix(".") else { return nil }
        return group
        #endif
    }

    /// The snapshot can be shared on this device (a signed iPhone or watch build).
    static var isAvailable: Bool { keychainGroup != nil }

    static func encode(_ snapshot: WidgetSnapshot) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(snapshot)
    }

    static func decode(_ data: Data) -> WidgetSnapshot? {
        try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func read(_ name: String = fileName) -> WidgetSnapshot? {
        readData(name).flatMap(decode)
    }

    /// Writes when the content changed (not only `writtenAt`); returns whether it wrote.
    @discardableResult
    static func write(_ snapshot: WidgetSnapshot, to name: String = fileName) -> Bool {
        guard isAvailable else { return false }
        if let old = read(name), old.sameContent(as: snapshot) { return false }
        guard let data = encode(snapshot) else { return false }
        return writeData(data, name: name)
    }

    // MARK: Keychain

    private static func baseQuery(_ name: String, group: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name,
            kSecAttrAccessGroup as String: group,
        ]
    }

    private static func readData(_ name: String) -> Data? {
        #if os(macOS)
        return nil
        #else
        guard let group = keychainGroup else { return nil }
        var query = baseQuery(name, group: group)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
        #endif
    }

    private static func writeData(_ data: Data, name: String) -> Bool {
        #if os(macOS)
        return false
        #else
        guard let group = keychainGroup else { return false }
        let query = baseQuery(name, group: group)
        // Lock Screen widgets and complications refresh while the device is locked; never synced to other devices.
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            for (key, value) in attributes { item[key] = value }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        if status != errSecSuccess { print("[Maria] Widget snapshot: keychain status \(status)") }
        return status == errSecSuccess
        #endif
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
