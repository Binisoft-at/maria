import Foundation
#if canImport(HealthKit) && !os(macOS)
import HealthKit

/// Writes finished sessions to Apple Health as mindful minutes. Nothing from Health is stored in iCloud.
@MainActor
final class HealthService {
    static let shared = HealthService()
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var mindfulType: HKCategoryType { HKCategoryType(.mindfulSession) }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [mindfulType], read: [mindfulType])
            return store.authorizationStatus(for: mindfulType) == .sharingAuthorized
        } catch {
            print("[Maria] Health authorization failed: \(error)")
            return false
        }
    }

    func saveMindfulSession(start: Date, end: Date) async {
        guard isAvailable, end.timeIntervalSince(start) >= 30 else { return }
        guard UserDefaults.standard.bool(forKey: "health.enabled") else { return }
        guard store.authorizationStatus(for: mindfulType) == .sharingAuthorized else { return }
        let sample = HKCategorySample(type: mindfulType, value: HKCategoryValue.notApplicable.rawValue, start: start, end: end)
        do {
            try await store.save(sample)
        } catch {
            print("[Maria] Saving mindful minutes failed: \(error)")
        }
    }
}
#endif
