#if DEBUG
import CoreData
import SwiftData

/// Development-only: pushes Maria's complete record schema to the CloudKit *development* environment,
/// so it can be deployed to Production in the CloudKit Console before the first TestFlight build.
enum CloudKitSchemaInitializer {
    enum Failure: LocalizedError {
        case noModel
        var errorDescription: String? { "Could not build the Core Data model from the SwiftData types." }
    }

    @MainActor
    static func run() throws {
        let types: [any PersistentModel.Type] = [Practice.self, PracticeCollection.self, Situation.self, SessionLog.self, Reminder.self]
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: types) else { throw Failure.noModel }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("maria-schema-init.sqlite")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: AppConfig.appCloudKitContainer)
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "MariaSchema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        try container.initializeCloudKitSchema()
        for store in container.persistentStoreCoordinator.persistentStores {
            try container.persistentStoreCoordinator.remove(store)
        }
    }
}
#endif
