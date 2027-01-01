import ChalkCore
import CloudKit
import Foundation

/// Sharing through iCloud. The user's copies are in one zone of their private database, shared as a whole.
///
/// Every call throws only `SharingError`, or `CancellationError` when its task was cancelled.
nonisolated struct CloudKitSharing: SharingCloud {
    /// Never change it: the copies and partners of everyone who shares are in this zone.
    static let zoneName = "SharedWorkouts"
    static let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    /// Shown to the person who is invited, with the user's name.
    static var title: String { String(localized: "Workouts in Chalk") }

    func accountID() async throws -> String { try await Cloud.accountID() }

    // MARK: Sharing one's own workouts

    func ownZone() async throws -> OwnZone {
        try await OwnZone.find {
            try await Cloud.mapping(.own) {
                _ = try await Cloud.perform(in: .private) { try await $0.recordZone(for: Self.zoneID) }
            }
        } share: {
            try await Cloud.mapping(.own) {
                let record = try await Cloud.perform(in: .private) {
                    try await $0.record(for: Self.shareID(in: Self.zoneID))
                }
                guard let share = record as? CKShare else { throw CKError(.internalError) }
                return OwnShare(share)
            }
        }
    }

    func startSharing() async throws -> OwnShare {
        try await OwnZone.start(find: ownZone, delete: stopSharing) {
            try await Cloud.mapping(.own) {
                let share = CKShare(recordZoneID: Self.zoneID)
                share.publicPermission = .none
                share[CKShare.SystemFieldKey.title] = Self.title
                let saved = try await Cloud.perform(in: .private) { database in
                    _ = try await database.save(CKRecordZone(zoneID: Self.zoneID))
                    return try await database.save(share)
                }
                guard let saved = saved as? CKShare else { throw CKError(.internalError) }
                return OwnShare(saved)
            }
        }
    }

    func stopSharing() async throws {
        do {
            try await Cloud.mapping(.own) {
                _ = try await Cloud.perform(in: .private) { try await $0.deleteRecordZone(withID: Self.zoneID) }
            }
        } catch SharingError.notShared {
            // Already gone.
        }
    }

    @concurrent
    func upload(
        _ copies: [SharedCopy], deleting ids: [UUID],
        didStore: @Sendable (_ saved: [SharedCopy], _ deleted: [UUID]) async -> Void
    ) async throws {
        try await UploadBatch.upload(copies, deleting: ids, didStore: didStore) { batch in
            let records = batch.saves.map { SharedRecord.make(from: $0, in: Self.zoneID) }
            let deletions = batch.deletions.map { SharedRecord.id($0, in: Self.zoneID) }
            let results = try await Cloud.perform(in: .private) {
                // Not atomically, so that one bad copy does not keep the others from arriving.
                try await $0.modifyRecords(saving: records, deleting: deletions, savePolicy: .allKeys, atomically: false)
            }
            return .init(saves: results.saveResults, deletions: results.deleteResults) {
                UUID(uuidString: $0.recordName)
            }
        }
    }

    // MARK: Following a partner

    func accept(_ invitation: SharingInvitation) async throws {
        guard case .cloudKit(let metadata) = invitation else { return }
        guard metadata.participantRole != .owner else { throw SharingError.ownInvitation }
        guard metadata.participantStatus != .accepted else { return }
        try await Cloud.mapping(.partner) { _ = try await Cloud.container.accept(metadata) }
    }

    func partners() async throws -> [Partner] {
        try await Cloud.mapping(.partner) {
            try await Cloud.perform(in: .shared) { database in
                let zones = try await database.allRecordZones().map(\.zoneID).filter { $0.zoneName == Self.zoneName }
                guard !zones.isEmpty else { return [] }
                let shares = try await database.records(for: zones.map(Self.shareID))
                return try zones.compactMap { try Partner(zone: $0, share: shares[Self.shareID(in: $0)]) }
            }
        }
    }

    @concurrent
    func changes(from partner: Partner.ID, since token: Data?) async throws -> PartnerChanges {
        try await Cloud.mapping(.partner) {
            try await PartnerChanges.collect(since: token.flatMap(CKServerChangeToken.read)) { token in
                let page = try await Cloud.perform(in: .shared) {
                    try await $0.recordZoneChanges(inZoneWith: partner.zoneID, since: token)
                }
                return PartnerChanges.Page(
                    records: try page.modificationResultsByID.values.map { try $0.get().record },
                    deleted: page.deletions.compactMap { SharedRecord.workoutID(of: $0.recordID, type: $0.recordType) },
                    token: page.changeToken, moreComing: page.moreComing)
            }
        }
    }

    /// A participant leaves by deleting the share record from their shared database, for a shared zone too. CloudKit
    /// then removes only them (see `CKShare` in Apple's documentation). It refuses to delete the zone itself.
    func leave(_ partner: Partner.ID) async throws {
        try await Cloud.mapping(.partner) {
            do {
                _ = try await Cloud.perform(in: .shared) {
                    try await $0.deleteRecord(withID: Self.shareID(in: partner.zoneID))
                }
            } catch let error as CKError where error.meansMissing {
                // The partner ended it first.
            } catch let error as CKError where error.code == .permissionFailure {
                // Elsewhere this means that the user has no access any more. Here it means they are still in.
                throw SharingError.failed(code: error.errorCode)
            }
        }
    }
}

// MARK: - Calling CloudKit

private nonisolated extension CloudKitSharing {
    static func shareID(in zone: CKRecordZone.ID) -> CKRecord.ID {
        CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
    }
}
