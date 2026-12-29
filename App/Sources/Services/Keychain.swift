import Foundation
import Security

/// Small Keychain wrapper. Items sync through iCloud Keychain so the ElevenLabs key
/// you enter on the iPhone also appears on the Mac.
///
/// Keys every Binisoft app may use (the ElevenLabs key) live in the shared keychain group under the service
/// `at.binisoft.shared` (docs/THALIA_EXCHANGE.md, "Gemeinsamer ElevenLabs-Schlüssel"): Hera and the other apps read the
/// same item, and removing it removes it for all of them. Nothing secret is ever logged.
enum Keychain {
    /// Maria's own items – and the ElevenLabs key from before the shared group.
    private static let service = "at.binisoft.maria"
    /// The items the Binisoft apps share.
    private static let sharedService = "at.binisoft.shared"

    static func string(for account: String) -> String? {
        read(baseQuery(account))
    }

    @discardableResult
    static func set(_ value: String, for account: String) -> Bool {
        delete(account)
        var query = baseQuery(account)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
    }

    // MARK: Shared with the other Binisoft apps

    /// "TEAMID.at.binisoft.shared" from Info.plist `SharedKeychainGroup` (= `$(SHARED_KEYCHAIN_GROUP)`). nil when the
    /// key is missing or the build is unsigned (no team prefix: empty, "$(…)", ".at…" or "at.…") – then the shared
    /// key keeps Maria's own place, as before.
    static let sharedGroup: String? = {
        let group = (Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if group.isEmpty || group.contains("$(") || group.hasPrefix(".") || group.hasPrefix("at.") { return nil }
        return group
    }()

    /// Accounts whose old item was already offered to the shared group in this run – one try per launch.
    nonisolated(unsafe) private static var moveTried: Set<String> = []

    /// A key the Binisoft apps share: first the shared item, then Maria's old one. Found only the old one: it is
    /// written to the shared group once, and the old item is deleted only after the new one reads back.
    static func sharedString(for account: String) -> String? {
        guard let group = sharedGroup else { return string(for: account) }
        if let shared = read(sharedQuery(account, group: group)), !shared.isEmpty { return shared }
        guard let old = string(for: account), !old.isEmpty else { return nil }
        if !moveTried.contains(account) {
            moveTried.insert(account)
            if write(old, to: sharedQuery(account, group: group)), read(sharedQuery(account, group: group)) == old {
                delete(account)
            }
        }
        return old
    }

    /// Saves a shared key for every Binisoft app. Without the group (unsigned build, missing entitlement) it stays in
    /// Maria's own place.
    @discardableResult
    static func setShared(_ value: String, for account: String) -> Bool {
        guard let group = sharedGroup else { return set(value, for: account) }
        if write(value, to: sharedQuery(account, group: group)), read(sharedQuery(account, group: group)) == value {
            // The old item must not come back after the key is removed later.
            delete(account)
            return true
        }
        return set(value, for: account)
    }

    /// Removes a shared key – for the other Binisoft apps too – and Maria's old item.
    static func deleteShared(_ account: String) {
        if let group = sharedGroup {
            SecItemDelete(sharedQuery(account, group: group) as CFDictionary)
        }
        delete(account)
    }

    // MARK: One item for every Binisoft app under its own service

    /// An item all Binisoft apps read under their common `service` (e.g. the test-notes inbox, `at.binisoft.test-notes`).
    /// Without the shared group (unsigned build) it stays in this app.
    static func sharedItem(service: String, account: String) -> String? {
        read(itemQuery(service: service, account: account))
    }

    @discardableResult
    static func setSharedItem(_ value: String, service: String, account: String) -> Bool {
        write(value, to: itemQuery(service: service, account: account))
    }

    /// Removes the item – for every Binisoft app.
    static func deleteSharedItem(service: String, account: String) {
        SecItemDelete(itemQuery(service: service, account: account) as CFDictionary)
    }

    private static func itemQuery(service: String, account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
        ]
        if let sharedGroup { query[kSecAttrAccessGroup as String] = sharedGroup }
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    // MARK: Queries

    private static func read(_ base: [String: Any]) -> String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Update in place, or add when there is none yet.
    private static func write(_ value: String, to base: [String: Any]) -> Bool {
        let data = Data(value.utf8)
        let changes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(base as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var query = base
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(query as CFDictionary, nil)
        }
        return status == errSecSuccess
    }

    private static func baseQuery(_ account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    private static func sharedQuery(_ account: String, group: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: sharedService,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: group,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }
}
