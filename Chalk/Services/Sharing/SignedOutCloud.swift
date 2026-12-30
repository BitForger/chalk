import ChalkCore
import Foundation

/// For temporary stores, which must never reach iCloud.
nonisolated struct SignedOutCloud: SharingCloud {
    func accountID() async throws -> String { throw SharingError.noAccount }
    func ownShare() async throws -> OwnShare? { throw SharingError.noAccount }
    func startSharing() async throws -> OwnShare { throw SharingError.noAccount }
    func stopSharing() async throws { throw SharingError.noAccount }
    func upload(
        _ copies: [SharedCopy], deleting ids: [UUID],
        didStore: @Sendable (_ saved: [SharedCopy], _ deleted: [UUID]) async -> Void
    ) async throws { throw SharingError.noAccount }
    func accept(_ invitation: SharingInvitation) async throws { throw SharingError.noAccount }
    func partners() async throws -> [Partner] { throw SharingError.noAccount }
    func changes(from partner: Partner.ID, since token: Data?) async throws -> PartnerChanges {
        throw SharingError.noAccount
    }
    func leave(_ partner: Partner.ID) async throws { throw SharingError.noAccount }
}
