import Foundation
import MariaCore

/// Per-practice breathing choices (quick mode, own cycles). Device-local, so the iCloud schema stays untouched.
enum BreathingStore {
    private static func key(_ practiceID: String) -> String { "breathing.options.\(practiceID)" }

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
    }

    /// The practice the way it was set up on this device.
    static func apply(to spec: PracticeSpec) -> PracticeSpec {
        guard spec.hasBreathing else { return spec }
        return spec.applying(options(for: spec.id))
    }
}
