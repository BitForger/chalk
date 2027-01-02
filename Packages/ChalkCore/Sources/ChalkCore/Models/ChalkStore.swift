import Foundation
import SwiftData

/// Creates the SwiftData container. The app and widgets share one file in the app group.
public enum ChalkStore {
    public static let appGroup = "group.dev.bitforger.chalk"
    public static let cloudContainer = "iCloud.dev.bitforger.chalk"

    /// The shared on-disk store. Only the app process may ask to sync it with the user's iCloud: widgets, previews
    /// and tests never do, and two containers must never sync one file. Every other way to make a store leaves sync off.
    public static func shared(syncs: Bool = false) throws -> ModelContainer {
        let directory = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup) ?? .applicationSupportDirectory
        let folder = directory.appending(path: "Database", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Chalk.store")
        return try container(at: url, syncs: syncs)
    }

    public static func container(at url: URL) throws -> ModelContainer {
        try container(at: url, syncs: false)
    }

    private static func container(at url: URL, syncs: Bool) throws -> ModelContainer {
        try make(ModelConfiguration(
            schema: schema, url: url, cloudKitDatabase: syncs ? .private(cloudContainer) : .none))
    }

    /// For tests and previews.
    public static func inMemory() throws -> ModelContainer {
        try make(ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private static var schema: Schema { Schema(versionedSchema: CurrentSchema.self) }

    private static func make(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: schema, migrationPlan: ChalkMigrationPlan.self, configurations: configuration)
    }
}
