import Foundation
import HealthKit
import MariaCore

/// Measures the pulse during a session with a mind-and-body workout session: it keeps Maria running with the
/// wrist down (instead of the mindfulness runtime session) and makes the watch read the heart rate every few
/// seconds. The workout itself is discarded at the end – Maria saves mindful minutes, not a workout – and the
/// readings stay on the watch.
@MainActor
final class HeartRateMonitor: NSObject {
    static let enabledKey = "watch.heartRate"

    /// Settings on the watch: "Measure heart rate" (on by default).
    static var isEnabled: Bool {
        // bool(forKey:) also reads a launch argument ("-watch.heartRate NO" arrives as a string).
        get { UserDefaults.standard.object(forKey: enabledKey) == nil ? true : UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private static let store = HKHealthStore()
    private static var heartRateType: HKQuantityType { HKQuantityType(.heartRate) }

    /// Not asked yet – the Today page offers it once, and the first run asks before it starts.
    static var needsAuthorization: Bool {
        HKHealthStore.isHealthDataAvailable() && isEnabled
            && store.authorizationStatus(for: HKObjectType.workoutType()) == .notDetermined
    }

    /// Asks once – before the first run or from the Today page, never at launch – for the workout session and
    /// reading the heart rate.
    static func requestAuthorizationIfNeeded() async {
        guard HKHealthStore.isHealthDataAvailable(), isEnabled else { return }
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .notDetermined else { return }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [heartRateType])
        } catch {
            print("[Maria] Heart rate authorization failed: \(error)")
        }
    }

    /// A workout session may start (the read permission itself can't be seen – no readings then simply means no curve).
    static var canMeasure: Bool {
        HKHealthStore.isHealthDataAvailable() && isEnabled
            && store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    /// A workout session is running (and with it the water lock of the cold shower can be offered).
    var isRunning: Bool { session != nil }
    private var origin = Date()
    private(set) var readings: [HeartRateSample] = []
    /// The latest pulse, for the live display.
    private(set) var current: Int?
    var onReading: ((Int) -> Void)?
    /// The workout session failed or the system ended it (e.g. another workout started) – nothing keeps the app
    /// running with the wrist down any more, so the caller starts its runtime session instead.
    var onFailure: (() -> Void)?

    /// Starts measuring; false when the workout session can't start (then use the runtime session instead).
    func start() -> Bool {
        guard Self.canMeasure else { return false }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .mindAndBody
        configuration.locationType = .unknown
        do {
            let session = try HKWorkoutSession(healthStore: Self.store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            let source = HKLiveWorkoutDataSource(healthStore: Self.store, workoutConfiguration: configuration)
            // Only the pulse is read – the workout is discarded, so collecting energy would only cost battery.
            source.disableCollection(for: HKQuantityType(.activeEnergyBurned))
            source.disableCollection(for: HKQuantityType(.basalEnergyBurned))
            builder.dataSource = source
            builder.delegate = self
            session.delegate = self
            self.session = session
            self.builder = builder
            let now = Date()
            origin = now
            session.startActivity(with: now)
            builder.beginCollection(withStart: now) { _, error in
                if let error { print("[Maria] Heart rate collection failed: \(error)") }
            }
            return true
        } catch {
            print("[Maria] Workout session failed: \(error)")
            return false
        }
    }

    /// Readings are timed from here on (the countdown before it counts as "before").
    func markStart(_ date: Date) {
        let shift = date.timeIntervalSince(origin)
        readings = readings.map { HeartRateSample(t: $0.t - shift, bpm: $0.bpm) }
        origin = date
    }

    /// Ends the session and discards the workout; the readings stay here.
    func stop() {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        session.end()
        builder.endCollection(withEnd: Date()) { _, _ in
            builder.discardWorkout()
        }
    }

    /// Only for the session running now – our own `stop()` clears it first, so ending it ourselves isn't a failure.
    fileprivate func sessionLost(_ lost: ObjectIdentifier) {
        guard let session, ObjectIdentifier(session) == lost else { return }
        stop()
        onFailure?()
    }

    fileprivate func record(_ bpm: Double, at date: Date) {
        readings.append(HeartRateSample(t: date.timeIntervalSince(origin), bpm: bpm))
        current = Int(bpm.rounded())
        onReading?(Int(bpm.rounded()))
    }
}

extension HeartRateMonitor: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        let lost = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.sessionLost(lost) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        print("[Maria] Workout session failed: \(error)")
        let lost = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.sessionLost(lost) }
    }
}

extension HeartRateMonitor: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type), let statistics = workoutBuilder.statistics(for: type),
              let quantity = statistics.mostRecentQuantity() else { return }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let date = statistics.mostRecentQuantityDateInterval()?.end ?? Date()
        Task { @MainActor in self.record(bpm, at: date) }
    }
}

#if DEBUG
extension HeartRateMonitor {
    /// Screenshot runs: made-up readings (the simulator measures nothing) – a calm curve from `start` to `end` over
    /// `seconds`, one every 5 seconds, with a bump at each of `peaks` (seconds, beats added).
    func debugFill(seconds: TimeInterval, from start: Double, to end: Double, peaks: [(t: TimeInterval, bpm: Double)] = []) {
        guard seconds > 0 else { return }
        readings = stride(from: 0.0, through: seconds, by: 5).map { t in
            let x = t / seconds
            let eased = x * x * (3 - 2 * x)
            var bpm = start + (end - start) * eased + 1.5 * sin(t / 23)
            for peak in peaks {
                let d = (t - peak.t) / 40
                bpm += peak.bpm * exp(-d * d)
            }
            return HeartRateSample(t: t, bpm: bpm)
        }
    }
}
#endif
