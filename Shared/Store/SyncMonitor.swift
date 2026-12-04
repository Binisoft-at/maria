import Foundation
import CoreData
import CloudKit
import Observation

/// Watches the CloudKit mirroring events behind SwiftData so Settings can show
/// whether iCloud sync actually works (setup, last upload, last download, current problem).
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
    private(set) var account: Account = .unknown
    /// Increments after every successful download – used to merge duplicates that just arrived.
    private(set) var importCount = 0

    @ObservationIgnored private var token: NSObjectProtocol?

    /// The problem to show, only while the most recent event of that kind failed.
    var currentProblem: String? {
        for event in [lastExport, lastImport, setup] {
            if let event, !event.succeeded, let error = event.error { return error }
        }
        return nil
    }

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
        case .setup:
            setup = item
        case .export:
            lastExport = item
        case .import:
            lastImport = item
            if item.succeeded { importCount += 1 }
        @unknown default:
            break
        }
    }

    func refreshAccount() async {
        guard !MariaStore.isScreenshotRun else {
            account = .unavailable("Screenshot run")
            return
        }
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

    /// Turns CloudKit errors into something readable, including the first per-record reason of a partial failure.
    nonisolated static func describe(_ error: Error) -> String {
        var ns = error as NSError
        if ns.domain != CKError.errorDomain, let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            ns = underlying
        }
        guard ns.domain == CKError.errorDomain, let code = CKError.Code(rawValue: ns.code) else {
            return ns.localizedDescription
        }
        var text = name(of: code)
        if code == .partialFailure,
           let partial = ns.userInfo[CKPartialErrorsByItemIDKey] as? NSDictionary,
           let first = partial.allValues.first as? NSError,
           let firstCode = CKError.Code(rawValue: first.code) {
            text += " – \(name(of: firstCode))"
        }
        return text + " (CloudKit \(ns.code))"
    }

    nonisolated private static func name(of code: CKError.Code) -> String {
        switch code {
        case .partialFailure: return "Some records failed"
        case .serverRecordChanged: return "changed on another device at the same time (retried automatically)"
        case .unknownItem: return "record no longer exists (deleted elsewhere)"
        case .zoneNotFound, .userDeletedZone: return "iCloud data zone missing – it is recreated automatically"
        case .networkUnavailable, .networkFailure: return "No internet connection"
        case .notAuthenticated: return "Not signed into iCloud"
        case .quotaExceeded: return "iCloud storage is full"
        case .requestRateLimited, .zoneBusy, .serviceUnavailable: return "iCloud is busy – will retry"
        case .serverRejectedRequest, .invalidArguments: return "iCloud rejected a record – the CloudKit schema may need deploying"
        case .badContainer, .missingEntitlement, .permissionFailure: return "App is not allowed to use this iCloud container"
        case .accountTemporarilyUnavailable: return "iCloud account temporarily unavailable"
        case .limitExceeded: return "Too many changes at once – retried in smaller batches"
        case .changeTokenExpired: return "Sync position expired – resyncing"
        default: return "iCloud error"
        }
    }
}
