import Foundation
import CoreData
import CloudKit
import Observation

/// Watches the CloudKit mirroring events behind SwiftData so Settings can show
/// whether iCloud sync actually works (setup, last upload, last download, last error).
@MainActor
@Observable
final class SyncMonitor {
    static let shared = SyncMonitor()

    struct Event: Equatable {
        var succeeded: Bool
        var date: Date
        var error: String?
    }

    enum Account: Equatable {
        case unknown
        case available
        case unavailable(String)
    }

    private(set) var setup: Event?
    private(set) var lastExport: Event?
    private(set) var lastImport: Event?
    private(set) var lastError: String?
    private(set) var account: Account = .unknown

    @ObservationIgnored private var token: NSObjectProtocol?

    /// Call before the ModelContainer is created so the setup event is captured.
    func start() {
        guard token == nil else { return }
        token = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                  let end = event.endDate else { return }
            let item = Event(succeeded: event.succeeded, date: end, error: event.error.map(SyncMonitor.describe))
            let type = event.type
            MainActor.assumeIsolated {
                SyncMonitor.shared.record(item, type: type)
            }
        }
    }

    private func record(_ item: Event, type: NSPersistentCloudKitContainer.EventType) {
        switch type {
        case .setup: setup = item
        case .export: lastExport = item
        case .import: lastImport = item
        @unknown default: break
        }
        if let error = item.error { lastError = error }
    }

    func refreshAccount() async {
        do {
            let status = try await CKContainer(identifier: AppConfig.appCloudKitContainer).accountStatus()
            switch status {
            case .available: account = .available
            case .noAccount: account = .unavailable("Not signed into iCloud")
            case .restricted: account = .unavailable("iCloud is restricted on this device")
            case .temporarilyUnavailable: account = .unavailable("iCloud is temporarily unavailable")
            case .couldNotDetermine: account = .unavailable("Could not determine the iCloud account")
            @unknown default: account = .unavailable("Unknown iCloud status")
            }
        } catch {
            account = .unavailable(SyncMonitor.describe(error))
        }
    }

    /// One line per event for the Settings screen.
    func line(_ event: Event?) -> String {
        guard let event else { return "Not yet" }
        let time = event.date.formatted(date: .omitted, time: .shortened)
        return event.succeeded ? "✓ \(time)" : "✗ \(time)"
    }

    nonisolated static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if let partial = ns.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error], let first = partial.values.first {
            return "\(ns.localizedDescription) – \((first as NSError).localizedDescription)"
        }
        return ns.localizedDescription
    }
}
