import ChalkCore
import Foundation

/// A partner with their workouts, as cached on this device.
nonisolated struct FollowedPartner: Identifiable, Codable, Equatable, Sendable {
    private(set) var partner: Partner
    /// The iCloud account of the user that follows them.
    let accountID: String
    /// Newest first.
    private(set) var workouts: [SharedWorkout] = []
    private(set) var refreshedAt: Date?

    /// Workouts written by a newer Chalk.
    private var unreadable: Set<UUID> = []
    private var token: Data?
    /// The Chalk that last asked for changes.
    private var appVersion: String?

    init(_ partner: Partner, accountID: String) {
        self.partner = partner
        self.accountID = accountID
    }

    var id: Partner.ID { partner.id }
    /// `nil` when iCloud does not tell.
    var name: String? { partner.name }
    /// Whether some workouts are missing here until Chalk is updated.
    var needsNewerChalk: Bool { !unreadable.isEmpty }

    /// Where to carry on from. `nil`, for everything, once an updated Chalk may be able to read more.
    func token(for version: String) -> Data? {
        unreadable.isEmpty || appVersion == version ? token : nil
    }

    /// Merging the same changes again makes no difference.
    mutating func merge(_ changes: PartnerChanges, from partner: Partner, at date: Date, appVersion: String) {
        self.partner = Partner(id: partner.id, name: partner.name ?? name)
        var byID: [UUID: SharedWorkout] = [:]
        if changes.isComplete {
            unreadable = []
        } else {
            byID = Dictionary(workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        for workout in changes.workouts {
            byID[workout.id] = workout
            unreadable.remove(workout.id)
        }
        // What was known of these is outdated.
        for id in changes.unreadable {
            byID[id] = nil
            unreadable.insert(id)
        }
        for id in changes.deleted {
            byID[id] = nil
            unreadable.remove(id)
        }
        workouts = byID.values.sorted { ($0.startedAt, $0.id) > ($1.startedAt, $1.id) }
        token = changes.token
        refreshedAt = date
        self.appVersion = appVersion
    }
}
