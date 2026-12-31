import ChalkCore
import CloudKit
import Foundation

/// Everything Chalk asks of iCloud for sharing. `CloudKitSharing` is the real one; tests and sample data use fakes.
///
/// The user's copies are in one record zone of their private database. The zone holds nothing else, so ending
/// sharing is deleting it. Partners see it, read-only, in their shared database.
/// Every call can be repeated safely, and throws a `SharingError`.
nonisolated protocol SharingCloud: Sendable {
    /// Identifies the iCloud account, without saying who it is.
    func accountID() async throws -> String

    // MARK: Sharing one's own workouts

    /// What this account shares.
    func ownZone() async throws -> OwnZone
    /// Returns the share if there is one. Otherwise creates it with an empty zone, in place of one without a share.
    func startSharing() async throws -> OwnShare
    /// Deletes the zone, and with it the share and every copy.
    func stopSharing() async throws
    /// Uploads and deletes copies. Reports each batch that arrived, so a later failure does not repeat them.
    /// Throws `.notShared` when the zone is gone. It must never be created again here: sharing was ended elsewhere.
    func upload(
        _ copies: [SharedCopy], deleting ids: [UUID],
        didStore: @Sendable (_ saved: [SharedCopy], _ deleted: [UUID]) async -> Void
    ) async throws

    // MARK: Following a partner

    /// Accepts an invitation the user opened. Accepting twice is fine.
    func accept(_ invitation: SharingInvitation) async throws
    /// Everyone who shares their workouts with this account.
    func partners() async throws -> [Partner]
    /// What changed since `token`, or everything without one. Starts over by itself when the token has expired.
    /// Throws `.accessRemoved` when the partner no longer shares.
    func changes(from partner: Partner.ID, since token: Data?) async throws -> PartnerChanges
    /// Stops following. The partner's own copies are not touched.
    func leave(_ partner: Partner.ID) async throws
}

/// The zone with the user's copies, as found in iCloud.
nonisolated enum OwnZone: Sendable {
    /// This account shares nothing.
    case missing
    /// The copies are there, but nobody else can see them: ending sharing was cut short.
    case withoutShare
    case shared(OwnShare)
}

/// The user's own share.
nonisolated struct OwnShare: Sendable {
    struct Participant: Identifiable, Hashable, Sendable {
        let id: String
        /// `nil` when iCloud does not tell.
        let name: String?
        let hasAccepted: Bool
    }

    /// Without the user themselves.
    let participants: [Participant]
    /// For the system's sharing sheet.
    let share: CKShare
}

/// Someone whose workouts the user follows.
nonisolated struct Partner: Identifiable, Hashable, Codable, Sendable {
    /// The zone in the shared database.
    struct ID: Hashable, Codable, Sendable {
        let zoneName: String
        let ownerName: String
    }

    let id: ID
    /// `nil` when iCloud does not tell.
    let name: String?
}

nonisolated struct PartnerChanges: Sendable {
    /// Whether `workouts` is everything there is, rather than additions to what is already known.
    var isComplete: Bool
    var workouts: [SharedWorkout]
    var deleted: [UUID]
    /// Workouts written by a newer Chalk, which this one cannot read.
    var unreadable: [UUID]
    var token: Data?
}

/// An invitation the user opened from a message.
nonisolated enum SharingInvitation: Sendable {
    case cloudKit(CKShare.Metadata)
    #if DEBUG
    /// For fakes: CloudKit's own cannot be made by hand.
    case sample(Partner)
    #endif

    var partnerID: Partner.ID {
        switch self {
        case .cloudKit(let metadata):
            let zone = metadata.share.recordID.zoneID
            return Partner.ID(zoneName: zone.zoneName, ownerName: zone.ownerName)
        #if DEBUG
        case .sample(let partner): return partner.id
        #endif
        }
    }
}

nonisolated enum SharingError: Error, Equatable {
    /// Not signed in to iCloud, or iCloud is off for Chalk.
    case noAccount
    /// iCloud is not allowed on this device, for example by Screen Time.
    case restricted
    case offline
    /// iCloud asked to wait.
    case busy(retryAfter: TimeInterval?)
    case storageFull
    /// The user's zone does not exist, or not any more.
    case notShared
    /// The user is signed in to another iCloud account than the one this device shares from. That one still shares.
    case otherAccount
    /// The partner stopped sharing or removed the user.
    case accessRemoved
    /// The invitation was opened by the person who sent it.
    case ownInvitation
    /// Anything else, with CloudKit's error code for support.
    case failed(code: Int)
}
