import Foundation

/// The language Maria speaks and shows. English is the source language, German is complete.
///
/// The choice is stored in UserDefaults (`maria.language`: "de", "en" or missing for automatic).
/// Automatic means German as soon as German is one of the device's preferred languages.
public enum AppLanguage: String, Codable, CaseIterable, Sendable, Identifiable {
    case en
    case de

    public var id: String { rawValue }

    public static let overrideKey = "maria.language"

    /// The language in use right now. Asked for every `tr()` – dozens of times per screen – so it is worked out once
    /// and kept until `chosen` changes (or `reload()` is called).
    public static var current: AppLanguage {
        LanguageCache.shared.value(resolve)
    }

    /// The choice as stored right now (no cache).
    static func resolve() -> AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: overrideKey), let chosen = AppLanguage(rawValue: raw) {
            return chosen
        }
        return deviceDefault
    }

    /// Forgets the kept language: the next `current` reads the setting again – e.g. after the device's languages
    /// changed while the app was running, or after `maria.language` was written without `chosen`.
    public static func reload() {
        LanguageCache.shared.invalidate()
    }

    /// German if any of the device's preferred languages is German, otherwise English.
    public static var deviceDefault: AppLanguage {
        Locale.preferredLanguages.contains(where: { $0.lowercased().hasPrefix("de") }) ? .de : .en
    }

    /// nil = automatic.
    public static var chosen: AppLanguage? {
        get { UserDefaults.standard.string(forKey: overrideKey).flatMap(AppLanguage.init(rawValue:)) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.rawValue, forKey: overrideKey)
            } else {
                UserDefaults.standard.removeObject(forKey: overrideKey)
            }
            LanguageCache.shared.invalidate()
        }
    }

    public var name: String {
        switch self {
        case .en: return "English"
        case .de: return "Deutsch"
        }
    }

    /// The language with the device's region ("de_AT", "en_US") so dates and numbers stay local.
    public var locale: Locale {
        let parts = Locale.current.identifier.split(whereSeparator: { $0 == "_" || $0 == "-" })
        if parts.count > 1, let region = parts.last, region.count == 2 {
            return Locale(identifier: "\(rawValue)_\(region.uppercased())")
        }
        return Locale(identifier: rawValue)
    }

    /// Spoken German takes longer per word than English (timing estimates).
    public var paceFactor: Double {
        switch self {
        case .en: return 1
        case .de: return 0.88
        }
    }

    /// The word for a number, as a voice should say it (1 → "one" / "eins").
    public func numberWord(_ n: Int) -> String {
        switch self {
        case .en: return NumberWords.english(n)
        case .de: return NumberWords.german(n)
        }
    }
}

/// Picks the English or German text for the current language (for texts that live in MariaCore).
public func tr(_ en: String, _ de: String) -> String {
    AppLanguage.current == .de ? de : en
}

/// `AppLanguage.current`, worked out once. Thread-safe: `tr()` runs on the main thread and in background work alike.
final class LanguageCache: @unchecked Sendable {
    static let shared = LanguageCache()

    private let lock = NSLock()
    private var cached: AppLanguage?

    func value(_ make: () -> AppLanguage) -> AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }
        let fresh = make()
        cached = fresh
        return fresh
    }

    func invalidate() {
        lock.lock()
        cached = nil
        lock.unlock()
    }
}

enum NumberWords {
    private static let englishSmall = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                                       "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                                       "eighteen", "nineteen"]
    private static let englishTens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let germanSmall = ["null", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn",
                                      "elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn",
                                      "neunzehn"]
    private static let germanTens = ["", "", "zwanzig", "dreißig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig"]

    static func english(_ n: Int) -> String {
        guard n >= 0 else { return "minus " + english(-n) }
        if n < 20 { return englishSmall[n] }
        if n < 100 { return englishTens[n / 10] + (n % 10 == 0 ? "" : "-" + englishSmall[n % 10]) }
        if n < 1000 {
            let rest = n % 100
            return englishSmall[n / 100] + " hundred" + (rest == 0 ? "" : " " + english(rest))
        }
        return String(n)
    }

    static func german(_ n: Int) -> String {
        guard n >= 0 else { return "minus " + german(-n) }
        if n < 20 { return germanSmall[n] }
        if n < 100 {
            let unit = n % 10
            if unit == 0 { return germanTens[n / 10] }
            let unitWord = unit == 1 ? "ein" : germanSmall[unit]
            return unitWord + "und" + germanTens[n / 10]
        }
        if n < 1000 {
            let rest = n % 100
            let hundreds = n / 100 == 1 ? "hundert" : germanSmall[n / 100] + "hundert"
            return hundreds + (rest == 0 ? "" : german(rest))
        }
        return String(n)
    }

    /// Number words recognized in running text (both languages), for counts written out ("one… two… three…").
    static let recognized: Set<String> = {
        var words = Set<String>()
        for n in 0...100 {
            words.insert(english(n))
            words.insert(german(n))
        }
        return words
    }()

    static func isNumber(_ token: String) -> Bool {
        let cleaned = token.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.…;:!?-–—\"'“”„()"))
        guard !cleaned.isEmpty else { return false }
        if cleaned.allSatisfy({ $0.isASCII && $0.isNumber }) { return true }
        return recognized.contains(cleaned)
    }
}

extension SeedLibrary {
    /// The built-in library in a language.
    public static func csv(for language: AppLanguage) -> String {
        language == .de ? csvDE : csv
    }

    /// The built-in library in a language, with ids that stay the same across languages
    /// (situations are named by their English title, so a language switch updates them instead of adding new ones).
    public static func bundle(for language: AppLanguage) -> ImportBundle {
        var bundle = MariaCSV.parse(csv(for: language)).bundle
        guard language != .en else { return bundle }
        let english = MariaCSV.parse(csv).bundle
        for index in bundle.situations.indices where index < english.situations.count {
            bundle.situations[index].id = english.situations[index].id
        }
        return bundle
    }

    /// Built-in collection names: English name → name in the language (same practices, same order).
    public static func collectionNames(for language: AppLanguage) -> [String: String] {
        guard language != .en else { return [:] }
        let english = MariaCSV.parse(csv).bundle.practices
        let localized = MariaCSV.parse(csv(for: language)).bundle.practices
        var map: [String: String] = [:]
        for (a, b) in zip(english, localized) where a.id == b.id {
            for (en, other) in zip(a.collections, b.collections) { map[en] = other }
        }
        return map
    }
}
