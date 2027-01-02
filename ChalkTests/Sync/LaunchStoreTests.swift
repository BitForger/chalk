import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

/// Opening the store, with containers that never sync standing in for those that do.
@MainActor @Suite struct LaunchStoreTests {
    let settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))

    private struct Failure: Error {}

    /// What was opened and prepared, and which of it should fail.
    private final class Log {
        var steps: [String] = []
        var failsPreparing = false
        var failsSyncing = false
        /// The container that was prepared, for as long as anything holds it.
        weak var prepared: ModelContainer?
    }

    private let log = Log()

    private func open() throws -> LaunchStore {
        log.steps = []
        return try LaunchStore.open(settings: settings) { syncs in
            log.steps.append(syncs ? "open syncing" : "open")
            if syncs {
                #expect(log.prepared == nil, "Two containers would sync one file")
                if log.failsSyncing { throw Failure() }
            }
            return try ChalkStore.inMemory()
        } prepare: { container, stampsDates in
            log.steps.append(stampsDates ? "prepare" : "copy")
            log.prepared = container
            if log.failsPreparing { throw Failure() }
        }
    }

    @Test func offByDefault() throws {
        let store = try open()
        #expect(log.steps == ["open"])
        #expect(!store.isSyncing && store.failure == nil && !settings.hasStampedDates)
    }

    @Test func theStoreIsPreparedOnceBeforeItFirstSyncs() throws {
        settings.syncsWithICloud = true
        var store = try open()
        #expect(log.steps == ["open", "prepare", "open syncing"])
        #expect(store.isSyncing && store.failure == nil && settings.hasStampedDates)

        settings.syncsWithICloud = false
        store = try open()
        #expect(log.steps == ["open"] && !store.isSyncing)

        settings.syncsWithICloud = true
        store = try open()
        #expect(log.steps == ["open syncing"] && store.isSyncing)
    }

    /// Sync may start over after the store got a new version.
    @Test func aNewVersionIsCopiedOnceBeforeItSyncs() throws {
        settings.syncsWithICloud = true
        settings.hasStampedDates = true
        log.failsPreparing = true
        #expect(try !open().isSyncing)
        #expect(log.steps == ["open", "copy", "open"])
        log.failsPreparing = false
        #expect(try open().isSyncing)
        #expect(log.steps == ["open", "copy", "open syncing"])
        #expect(try open().isSyncing)
        #expect(log.steps == ["open syncing"])
    }

    @Test func aFailedPreparationOpensWithoutSyncAndIsTriedAgain() throws {
        settings.syncsWithICloud = true
        log.failsPreparing = true
        var store = try open()
        #expect(log.steps == ["open", "prepare", "open"])
        #expect(!store.isSyncing && store.failure is Failure && !settings.hasStampedDates)

        log.failsPreparing = false
        store = try open()
        #expect(store.isSyncing && settings.hasStampedDates)
    }

    @Test func aStoreThatCannotSyncStillOpens() throws {
        settings.syncsWithICloud = true
        log.failsSyncing = true
        let store = try open()
        #expect(log.steps == ["open", "prepare", "open syncing", "open"])
        #expect(!store.isSyncing && store.failure is Failure)
    }
}
