import Foundation
import SwiftData
import MariaCore

/// Builds the SwiftData container. Private CloudKit database in Maria's OWN container,
/// named explicitly because `.automatic` would pick the first container in the entitlements.
enum MariaStore {
    static let schema = Schema([
        Practice.self,
        PracticeCollection.self,
        Situation.self,
        SessionLog.self,
        Reminder.self,
    ])

    enum SyncState: Equatable {
        case iCloud(String)
        case localOnly(String)
    }

    private(set) static var syncState: SyncState = .localOnly(String(localized: "Not started"))

    @MainActor
    static let shared: ModelContainer = makeContainer()

    /// Debug screenshot runs (`-MariaScreenshot`) use an unsigned simulator build without iCloud
    /// entitlements, where touching CloudKit traps – they get a local store without CloudKit instead.
    static var isScreenshotRun: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-MariaScreenshot")
        #else
        return false
        #endif
    }

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        if isScreenshotRun && !inMemory {
            let config = ModelConfiguration("Maria-Screenshots", schema: schema, cloudKitDatabase: .none)
            if let container = try? ModelContainer(for: schema, configurations: [config]) { return container }
        }
        if inMemory || isScreenshotRun {
            let config = ModelConfiguration("Maria-Preview", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            // swiftlint:disable:next force_try
            return try! ModelContainer(for: schema, configurations: [config])
        }
        let containerID = AppConfig.appCloudKitContainer
        do {
            let config = ModelConfiguration("Maria", schema: schema, cloudKitDatabase: .private(containerID))
            let container = try ModelContainer(for: schema, configurations: [config])
            syncState = .iCloud(containerID)
            return container
        } catch {
            print("[Maria] CloudKit store unavailable: \(error). Falling back to a local store.")
            syncState = .localOnly(error.localizedDescription)
        }
        do {
            let local = ModelConfiguration("Maria-Local", schema: schema, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: [local])
        } catch {
            print("[Maria] Local store failed: \(error). Using memory only.")
            syncState = .localOnly(String(localized: "Memory only: \(error.localizedDescription)"))
            let memory = ModelConfiguration("Maria-Memory", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            // swiftlint:disable:next force_try
            return try! ModelContainer(for: schema, configurations: [memory])
        }
    }

    static var syncDescription: String {
        switch syncState {
        case .iCloud(let id): return String(localized: "Syncing with iCloud (\(id))")
        case .localOnly(let reason): return String(localized: "On this device only – \(reason)")
        }
    }

    static var isSyncing: Bool {
        if case .iCloud = syncState { return true }
        return false
    }
}
