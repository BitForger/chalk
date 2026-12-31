#if DEBUG
import ChalkCore
import CloudKit
import Foundation

/// iCloud in memory, for previews and `-sharing-sample`: one training partner to follow, and two people who join as
/// soon as the user shares.
actor SampleSharingCloud: SharingCloud {
    static let alex = Partner(id: .init(zoneName: "Sample", ownerName: "alex"), name: "Alex")

    private let workouts: [SharedWorkout]
    private var followed = [alex]
    private var isSharing = false

    init(now: Date = .now) {
        workouts = SampleSharedWorkouts.make(now: now)
    }

    func accountID() -> String { "sample" }

    func ownZone() -> OwnZone { isSharing ? .shared(share) : .missing }

    func startSharing() -> OwnShare {
        isSharing = true
        return share
    }

    func stopSharing() { isSharing = false }

    func upload(
        _ copies: [SharedCopy], deleting ids: [UUID],
        didStore: @Sendable (_ saved: [SharedCopy], _ deleted: [UUID]) async -> Void
    ) async throws {
        guard isSharing else { throw SharingError.notShared }
        await didStore(copies, ids)
    }

    func accept(_ invitation: SharingInvitation) throws {
        guard case .sample(let partner) = invitation else { throw SharingError.failed(code: 0) }
        if !followed.contains(where: { $0.id == partner.id }) { followed.append(partner) }
    }

    func partners() -> [Partner] { followed }

    func changes(from partner: Partner.ID, since token: Data?) throws -> PartnerChanges {
        guard followed.contains(where: { $0.id == partner }) else { throw SharingError.accessRemoved }
        return PartnerChanges(
            isComplete: token == nil, workouts: token == nil ? workouts : [], deleted: [], unreadable: [],
            token: Data("sample".utf8))
    }

    func leave(_ partner: Partner.ID) { followed.removeAll { $0.id == partner } }

    private var share: OwnShare {
        OwnShare(
            participants: [
                .init(id: "jordan", name: "Jordan", hasAccepted: true),
                .init(id: "invited", name: nil, hasAccepted: false),
            ],
            share: CKShare(recordZoneID: CKRecordZone.ID(zoneName: "Sample")))
    }
}
#endif
