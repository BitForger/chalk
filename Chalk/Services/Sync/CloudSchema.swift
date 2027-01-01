#if DEBUG
import ChalkCore
import CoreData
import SwiftData

/// Creates the record types of the stored models in CloudKit's development environment, for
/// `-initialize-cloud-schema`. Run it signed in to iCloud after the models changed, then deploy the schema to
/// production in CloudKit Console before the release. It works on an empty store of its own.
enum CloudSchema {
    static func initializeAndExit() -> Never {
        do {
            try initialize()
            print("CloudKit schema: initialized in \(ChalkStore.cloudContainer) (development).")
            exit(EXIT_SUCCESS)
        } catch {
            print("CloudKit schema: FAILED, nothing to deploy. \(error)")
            exit(EXIT_FAILURE)
        }
    }

    private static func initialize() throws {
        let folder = URL.temporaryDirectory.appending(path: "CloudKit Schema \(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: ChalkSchemaV3.models) else {
            throw CocoaError(.coreData)
        }
        let description = NSPersistentStoreDescription(url: folder.appending(path: "Schema.store"))
        description.cloudKitContainerOptions =
            NSPersistentCloudKitContainerOptions(containerIdentifier: ChalkStore.cloudContainer)
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "Chalk", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        nonisolated(unsafe) var failure: (any Error)?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        try container.initializeCloudKitSchema()
    }
}
#endif
