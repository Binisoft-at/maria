import Foundation
import Security
import MariaCore
import BinisoftKit

/// The Anthropic key another Binisoft app (Hera) keeps in its own keychain item in the shared access group – Maria
/// only reads it, to offer "use the key from your other Binisoft app" when it has none yet. The kit then saves it
/// as its own key (`AIService.saveKey`). The key is never shown, logged or kept anywhere else.
enum SisterAIKey {
    static let service = "at.binisoft.shared"
    static let account = "claude.api-key"

    /// The key, when one is there and looks like an Anthropic API key; nil on any error. Never in screenshot runs.
    static func find() -> String? {
        guard !MariaStore.isScreenshotRun else { return nil }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        // Info.plist BinisoftSharedKeychainGroup; nil when it is missing, empty, unresolved ("$(…)") or has no team
        // prefix (unsigned builds) – then every group this app may use is searched.
        if let group = AppIdentifiers.main.sharedKeychainGroup {
            query[kSecAttrAccessGroup as String] = group
        }
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let text = String(data: data, encoding: .utf8) else { return nil }
        let key = AIKey.normalized(text)
        guard AIKey.problem(with: key) == nil else { return nil }
        return key
    }
}
