import Foundation
import MariaCore

/// Keeps the app's own texts (string catalog) in the same language as its content.
/// iOS/macOS pick the app's UI language at launch, so a change applies fully after the next start;
/// SwiftUI views also get `AppLanguage.current.locale` right away (see RootView).
enum LanguageSync {
    private static let appleLanguagesKey = "AppleLanguages"

    /// At launch (`userChoice == false`) and after a change in Settings (`true`).
    static func apply(userChoice: Bool = false) {
        let defaults = UserDefaults.standard
        if userChoice && AppLanguage.chosen == nil {
            // Back to automatic: from the next start the device's languages decide again.
            defaults.removeObject(forKey: appleLanguagesKey)
            return
        }
        let wanted = AppLanguage.current.rawValue
        let uiLanguage = Bundle.main.preferredLocalizations.first ?? "en"
        if userChoice || !uiLanguage.hasPrefix(wanted) {
            defaults.set([wanted], forKey: appleLanguagesKey)
        }
    }
}
