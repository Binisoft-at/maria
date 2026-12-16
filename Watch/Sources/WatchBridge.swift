import Foundation
import WatchConnectivity
import MariaCore

/// Receives the phone's voice setup and its ElevenLabs clips, so the watch speaks with the same voice.
final class WatchBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchBridge()

    private static let setupKey = "watch.voiceSetup"
    private static let contextKey = "voiceSetup"
    private static let breathingKey = "breathing"
    private static let breathingStoreKey = "watch.breathingOptions"
    private static let languageKey = "language"

    /// Created once – asked for every spoken line.
    static let clipDirectory: URL = {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("VoiceClips", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// The phone's voice setup, nil until the phone has sent one.
    static var setup: VoiceSetup? {
        guard let data = UserDefaults.standard.data(forKey: setupKey) else { return nil }
        return try? JSONDecoder().decode(VoiceSetup.self, from: data)
    }

    /// Breathing choices made on the phone for a practice (quick mode, own cycles).
    static func breathingOptions(for practiceID: String) -> BreathingOptions {
        guard let all = UserDefaults.standard.dictionary(forKey: breathingStoreKey),
              let data = all[practiceID] as? Data,
              let options = try? JSONDecoder().decode(BreathingOptions.self, from: data) else { return .standard }
        return options
    }

    static func clipURL(named name: String) -> URL? {
        let url = clipDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static var clipCount: Int {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: clipDirectory.path)) ?? []
        return files.filter { $0.hasSuffix(".mp3") }.count
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func store(_ context: [String: Any]) {
        if let breathing = context[Self.breathingKey] as? [String: Data] {
            UserDefaults.standard.set(breathing, forKey: Self.breathingStoreKey)
        }
        // The watch speaks the iPhone's language.
        if let raw = context[Self.languageKey] as? String, let language = AppLanguage(rawValue: raw),
           AppLanguage.chosen != language {
            AppLanguage.chosen = language
            // The watch's own texts (string catalog) follow from the next start, not only from the one after.
            LanguageSync.apply()
        }
        // The morning routine, edited on the iPhone.
        if let routine = context[RoutineStore.contextKey] as? Data {
            // The prayer and incantation lists come with it (missing = empty on the iPhone).
            let prayers = context[RoutineStore.prayersContextKey] as? Data
            let incantations = context[RoutineStore.incantationsContextKey] as? Data
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    RoutineStore.shared.apply(routine)
                    RoutineStore.shared.applyPrayers(prayers)
                    RoutineStore.shared.applyIncantations(incantations)
                }
            }
        }
        guard let data = context[Self.contextKey] as? Data,
              (try? JSONDecoder().decode(VoiceSetup.self, from: data)) != nil else { return }
        UserDefaults.standard.set(data, forKey: Self.setupKey)
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated { store(session.receivedApplicationContext) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        store(applicationContext)
    }

    /// The file is deleted when this returns – move it right away.
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        if file.metadata?["kind"] as? String == "routineAudio" {
            // Incantations and music for the routine.
            guard let name = file.metadata?["name"] as? String, RoutineAudio.isValidName(name) else { return }
            let destination = RoutineAudio.url(name)
            try? FileManager.default.removeItem(at: destination)
            do {
                try FileManager.default.moveItem(at: file.fileURL, to: destination)
                // An incantation waiting for its recording can start now.
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .mariaRoutineChanged, object: nil)
                }
            } catch {
                print("[Maria] Could not keep routine audio: \(error)")
            }
            return
        }
        guard let name = file.metadata?["name"] as? String,
              name.hasSuffix(".mp3"), !name.contains("/"), !name.hasPrefix(".") else { return }
        let fm = FileManager.default
        let destination = Self.clipDirectory.appendingPathComponent(name)
        try? fm.removeItem(at: destination)
        do {
            try fm.moveItem(at: file.fileURL, to: destination)
        } catch {
            print("[Maria] Could not keep voice clip: \(error)")
        }
    }
}
