import Foundation
#if canImport(HealthKit) && !os(macOS)
import HealthKit
import SwiftUI
import MariaCore

/// Writes to Apple Health: finished sessions as mindful minutes and – only if you turn it on – your moods from
/// check-ins and sessions as State of Mind. Maria never reads either back, and nothing from Health is stored in
/// iCloud. Every sample carries a sync identifier, so saving the same session or mood again replaces it instead of
/// counting it twice.
@MainActor
final class HealthService {
    static let shared = HealthService()
    /// Device-local opt-in (UserDefaults, never iCloud): moods go to Health as State of Mind.
    nonisolated static let stateOfMindKey = "health.stateOfMind"
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var mindfulType: HKCategoryType { HKCategoryType(.mindfulSession) }
    private var moodType: HKStateOfMindType { HKObjectType.stateOfMindType() }

    /// The switch for State of Mind is on.
    var savesMoods: Bool { UserDefaults.standard.bool(forKey: Self.stateOfMindKey) }

    /// Demo, screenshot and preview runs never write to Health.
    private var isRealRun: Bool {
        let process = ProcessInfo.processInfo
        if MariaStore.isScreenshotRun { return false }
        if process.arguments.contains("-MariaDemoData") { return false }
        if process.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return false }
        return true
    }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            // Write only: Maria never reads Health data, so it doesn't ask to (App Review 5.1.1).
            try await store.requestAuthorization(toShare: [mindfulType], read: [])
            return store.authorizationStatus(for: mindfulType) == .sharingAuthorized
        } catch {
            print("[Maria] Health authorization failed: \(error)")
            return false
        }
    }

    /// Asked on its own when the State of Mind switch is turned on – write only, Maria never reads moods back.
    func requestStateOfMindAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [moodType], read: [])
            return store.authorizationStatus(for: moodType) == .sharingAuthorized
        } catch {
            print("[Maria] Health authorization (State of Mind) failed: \(error)")
            return false
        }
    }

    /// `syncID`: one per session (e.g. "maria.session.<journal uuid>") – a second save of the same session replaces
    /// the first instead of adding its minutes again.
    func saveMindfulSession(start: Date, end: Date, syncID: String? = nil) async {
        guard isAvailable, isRealRun, end.timeIntervalSince(start) >= 30 else { return }
        guard UserDefaults.standard.bool(forKey: "health.enabled") else { return }
        guard store.authorizationStatus(for: mindfulType) == .sharingAuthorized else { return }
        var metadata: [String: Any]?
        if let syncID {
            metadata = [HKMetadataKeySyncIdentifier: syncID, HKMetadataKeySyncVersion: Self.syncVersion()]
        }
        let sample = HKCategorySample(type: mindfulType, value: HKCategoryValue.notApplicable.rawValue, start: start, end: end, metadata: metadata)
        do {
            try await store.save(sample)
        } catch {
            print("[Maria] Saving mindful minutes failed: \(error)")
        }
    }

    // MARK: State of Mind

    /// A check-in: how pleasant it feels (valence), named with the labels that fit the answers.
    /// Call once when the result is shown (not on every slider move).
    func saveCheckIn(_ answers: CheckInAnswers, date: Date = Date()) async {
        await saveStateOfMind(valence: Self.valence(mood: answers.pleasantness), labels: Self.labels(for: answers),
                              association: .selfCare, date: date,
                              syncID: "maria.checkin.\(Int(date.timeIntervalSince1970))")
    }

    /// A session's mood (1 heavy … 5 bright), before or after it. `syncID`: one per session and moment, e.g.
    /// "maria.mood.<journal uuid>.after" – changing the mood later replaces the sample. `spiritual`: a prayer.
    func saveMood(_ mood: Int, date: Date, syncID: String, spiritual: Bool = false) async {
        guard (1...5).contains(mood) else { return }
        await saveStateOfMind(valence: Self.valence(mood: mood), labels: Self.labels(mood: mood),
                              association: spiritual ? .spirituality : .selfCare, date: date, syncID: syncID)
    }

    private func saveStateOfMind(valence: Double, labels: [HKStateOfMind.Label], association: HKStateOfMind.Association,
                                 date: Date, syncID: String) async {
        guard isAvailable, isRealRun, savesMoods else { return }
        guard store.authorizationStatus(for: moodType) == .sharingAuthorized else { return }
        let metadata: [String: Any] = [HKMetadataKeySyncIdentifier: syncID, HKMetadataKeySyncVersion: Self.syncVersion()]
        let sample = HKStateOfMind(date: date, kind: .momentaryEmotion, valence: valence, labels: labels,
                                   associations: [association], metadata: metadata)
        do {
            try await store.save(sample)
        } catch {
            print("[Maria] Saving State of Mind failed: \(error)")
        }
    }

    /// Later saves win: the version only has to grow.
    private static func syncVersion() -> Int {
        Int(Date().timeIntervalSince1970)
    }

    /// 1 … 5 → -1 … 1.
    nonisolated static func valence(mood: Int) -> Double {
        Double(min(5, max(1, mood)) - 3) / 2
    }

    /// The labels that name a check-in's answers (where Health has a word for them).
    nonisolated static func labels(for answers: CheckInAnswers) -> [HKStateOfMind.Label] {
        var labels: [HKStateOfMind.Label] = []
        func add(_ label: HKStateOfMind.Label) {
            if !labels.contains(label) { labels.append(label) }
        }
        switch CheckIn.quadrant(for: answers) {
        case .stressed: add(.stressed)
        case .drained: add(.drained)
        case .calm: add(.calm)
        case .energized: add(.excited)
        case .steady: break
        }
        if answers.mind.contains(.worried) { add(.worried) }
        if answers.mind.contains(.irritated) { add(.irritated) }
        if answers.mind.contains(.racing) { add(.overwhelmed) }
        if answers.mind.contains(.clear) { add(.peaceful) }
        if answers.body.contains(.relaxed) { add(.peaceful) }
        return labels
    }

    /// A session mood says little beyond its valence – only the clear ends get a word.
    nonisolated static func labels(mood: Int) -> [HKStateOfMind.Label] {
        switch mood {
        case 5: return [.happy]
        case 4: return [.content]
        default: return []
        }
    }
}

/// "Save moods to Apple Health" – for Settings on iPhone and Apple Watch. Off by default; asks for permission
/// when turned on and turns itself off again if Health says no.
struct StateOfMindToggle: View {
    @AppStorage(HealthService.stateOfMindKey) private var isOn = false

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(verbatim: tr("Save moods as State of Mind", "Stimmungen als Gemütszustand sichern"))
        }
        .onChange(of: isOn) { _, on in
            guard on else { return }
            Task { @MainActor in
                let granted = await HealthService.shared.requestStateOfMindAuthorization()
                if !granted { isOn = false }
            }
        }
    }

    /// One line for the section footer.
    static var footer: String {
        tr("Your check-ins and the mood after a session appear in Apple Health. Maria only writes them, never reads them back.",
           "Deine Check-ins und die Stimmung nach einer Sitzung erscheinen in Apple Health. Maria schreibt sie nur, liest sie nie zurück.")
    }
}
#endif
