import Foundation

/// The decisions, apart from the calls to CloudKit, so that tests can reach them. All calls throw `SharingError`.
nonisolated extension OwnZone {
    /// The zone is looked up for itself: a missing share alone does not tell whether there are copies. It comes first,
    /// so that a zone another device creates in between is not taken for one that was left behind.
    static func find(zone: () async throws -> Void, share: () async throws -> OwnShare) async throws -> OwnZone {
        do { try await zone() } catch SharingError.notShared { return .missing }
        do { return .shared(try await share()) } catch SharingError.notShared { return .withoutShare }
    }

    static func start(
        find: () async throws -> OwnZone, delete: () async throws -> Void, create: () async throws -> OwnShare
    ) async throws -> OwnShare {
        switch try await find() {
        case .shared(let existing): return existing
        // Its copies may be of workouts the user has deleted since. They must not be shared with whoever is invited now.
        case .withoutShare: try await delete()
        // Deleting to be safe could hit the zone of another device that starts right now.
        case .missing: break
        }
        do {
            return try await create()
        } catch {
            // Another device may have started at the same moment, and a zone has only one share. Then that one counts.
            guard case SharingError.failed = error, case .shared(let existing) = try await find() else { throw error }
            return existing
        }
    }
}
