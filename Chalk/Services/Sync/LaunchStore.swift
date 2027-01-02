import ChalkCore
import Foundation
import SwiftData

/// The store as the app opens it, at launch or when the switch changes, synced with iCloud when the user wants that.
struct LaunchStore {
    let container: ModelContainer
    /// Whether it syncs.
    var isSyncing = false
    /// Why it does not, although the user wants it to.
    var failure: (any Error)?

    /// Sync never keeps the history from opening: what fails for it is tried again the next time.
    /// - Parameter prepare: Runs before the first sync of every version of the store, on a container that does not sync
    ///   and is let go before the syncing one opens, because two containers must never sync one file. Opening it also
    ///   migrates the store without iCloud. Is told whether to stamp the dates, which only the first sync needs.
    static func open(
        settings: AppSettings, container: (_ syncs: Bool) throws -> ModelContainer,
        prepare: (_ container: ModelContainer, _ stampsDates: Bool) throws -> Void
    ) throws -> LaunchStore {
        guard settings.syncsWithICloud else { return try LaunchStore(container: container(false)) }
        do {
            if !settings.hasStampedDates || settings.preparedSyncVersion < SyncVersion.own {
                try autoreleasepool { try prepare(container(false), !settings.hasStampedDates) }
                settings.hasStampedDates = true
                settings.preparedSyncVersion = SyncVersion.own
            }
            return try LaunchStore(container: container(true), isSyncing: true)
        } catch {
            return try LaunchStore(container: container(false), failure: error)
        }
    }
}
