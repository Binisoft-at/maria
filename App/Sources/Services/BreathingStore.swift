import Foundation
import MariaCore

/// Per-practice breathing choices (quick mode, own cycles). Device-local, so the iCloud schema stays untouched.
enum BreathingStore {
    private static let prefix = "breathing.options."
    private static func key(_ practiceID: String) -> String { prefix + practiceID }

    static func options(for practiceID: String) -> BreathingOptions {
        guard let data = UserDefaults.standard.data(forKey: key(practiceID)),
              let options = try? JSONDecoder().decode(BreathingOptions.self, from: data) else { return .standard }
        return options
    }

    static func save(_ options: BreathingOptions, for practiceID: String) {
        if options.isStandard {
            UserDefaults.standard.removeObject(forKey: key(practiceID))
        } else if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: key(practiceID))
        }
        #if os(iOS)
        WatchBridge.shared.sync()
        #endif
    }

    /// Every stored choice (practice id → JSON), handed to the watch so practices start the same way there.
    static func all() -> [String: Data] {
        var result: [String: Data] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() where key.hasPrefix(prefix) {
            if let data = value as? Data { result[String(key.dropFirst(prefix.count))] = data }
        }
        return result
    }

    /// The practice the way it was set up on this device.
    static func apply(to spec: PracticeSpec) -> PracticeSpec {
        guard spec.hasBreathing else { return spec }
        return spec.applying(options(for: spec.id))
    }
}
