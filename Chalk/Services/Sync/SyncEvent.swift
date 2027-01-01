import Foundation

/// A step of the sync, as CloudKit reports it: once when it starts, and again when it ends.
nonisolated struct SyncEvent: Equatable, Sendable {
    enum Kind: Sendable { case setup, download, upload }

    enum Stage: Equatable, Sendable {
        case started
        case succeeded(Date)
        /// `nil` when there is nothing to tell the user, because the step was only cancelled.
        case failed(SharingError?)
    }

    var id: UUID
    var kind: Kind
    var stage: Stage
}

/// What the sync hears from the system.
nonisolated enum SyncNotice: Equatable, Sendable {
    case event(SyncEvent)
    /// The user signed in to or out of iCloud.
    case accountChanged
}

/// Why iCloud Sync does not work.
nonisolated enum SyncProblem: Equatable, LocalizedError {
    /// The store could not be opened with sync at this launch.
    case notStarted
    case iCloud(SharingError)

    var errorDescription: String? {
        switch self {
        case .notStarted:
            String(localized: "iCloud Sync couldn’t start. Your workouts are on this device. Check that it has free storage, then open Chalk again.")
        case .iCloud(let error):
            error.errorDescription
        }
    }
}
