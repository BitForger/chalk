import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// What can be checked of sync without iCloud. No test opens a store with sync, which would reach CloudKit.
@Suite struct SyncStoreTests {
    @Test func storesMadeForTestsAndFilesNeverSync() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "chalk-tests-\(UUID()).store")
        for container in [try ChalkStore.container(at: url), try ChalkStore.inMemory()] {
            #expect(container.configurations.map(\.cloudKitContainerIdentifier) == [nil])
        }
    }

    /// CloudKit refuses a store that breaks one of these, and the app would then open it without sync.
    @Test func everyModelCanSync() throws {
        let entities = Schema(versionedSchema: ChalkSchemaV4.self).entities
        #expect(entities.count == ChalkSchemaV4.models.count)
        for entity in entities {
            #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name) has a unique constraint")
            for attribute in entity.attributes {
                #expect(
                    attribute.isOptional || attribute.defaultValue != nil,
                    "\(entity.name).\(attribute.name) has no default")
            }
            for relationship in entity.relationships {
                #expect(relationship.isOptional, "\(entity.name).\(relationship.name) is not optional")
                #expect(relationship.inverseName != nil, "\(entity.name).\(relationship.name) has no inverse")
            }
        }
    }
}
