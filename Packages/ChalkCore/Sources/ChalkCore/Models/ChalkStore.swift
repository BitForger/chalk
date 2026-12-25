import Foundation
import SwiftData

/// Creates the SwiftData container. The app and widgets share one file in the app group.
public enum ChalkStore {
    public static let appGroup = "group.dev.bitforger.chalk"

    /// The shared on-disk store. Sync is off: turning it on means passing a CloudKit database here.
    public static func shared() throws -> ModelContainer {
        let directory = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup) ?? .applicationSupportDirectory
        let folder = directory.appending(path: "Database", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try container(at: folder.appending(path: "Chalk.store"))
    }

    public static func container(at url: URL) throws -> ModelContainer {
        try make(ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
    }

    /// For tests and previews.
    public static func inMemory() throws -> ModelContainer {
        try make(ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private static var schema: Schema { Schema(versionedSchema: ChalkSchemaV2.self) }

    private static func make(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: schema, migrationPlan: ChalkMigrationPlan.self, configurations: configuration)
    }
}
