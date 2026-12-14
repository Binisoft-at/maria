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

    #if os(iOS)
    nonisolated(unsafe) private static var pendingWatchSync: DispatchWorkItem?
    #endif

    static func save(_ options: BreathingOptions, for practiceID: String) {
        // Opening a practice "changes" the options to what is stored – nothing to write or send then.
        guard options != self.options(for: practiceID) else { return }
        if options.isStandard {
            UserDefaults.standard.removeObject(forKey: key(practiceID))
        } else if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: key(practiceID))
        }
        #if os(iOS)
        // Each tap on a cycles stepper lands here – the watch gets the result once the tapping stops.
        pendingWatchSync?.cancel()
        let work = DispatchWorkItem { WatchBridge.shared.sync() }
        pendingWatchSync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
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
