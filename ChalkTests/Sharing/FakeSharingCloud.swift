import ChalkCore
import CloudKit
import Foundation
@testable import Chalk

/// iCloud in memory. It can fail, stall, and tells what it was asked.
@MainActor final class FakeSharingCloud: nonisolated SharingCloud {
    enum Call: Hashable {
        case accountID, ownZone, start, stop, upload, accept, partners, changes, leave
    }

    /// The user's zone in one iCloud account.
    struct Zone {
        /// The payloads.
        var copies: [UUID: Data] = [:]
        /// `false` when ending sharing was cut short.
        var isShared = true
    }

    /// Someone who shares with the user. `history` only grows, and a token is a position in it.
    struct Sharer {
        enum Entry {
            case workout(SharedWorkout)
            /// Written by a newer Chalk.
            case newer(SharedWorkout)
            case deleted(UUID)
        }

        let partner: Partner
        var history: [Entry] = []
    }

    var account = "me"
    /// By account.
    var zones: [String: Zone] = [:]
    /// The payloads in the zone of the account signed in. `nil` when there is no zone.
    var copies: [UUID: Data]? {
        get { zones[account]?.copies }
        set { zones[account] = newValue.map { Zone(copies: $0) } }
    }
    var sharers: [Sharer] = []
    /// Accepted, but iCloud does not list them yet.
    var unlisted: Set<Partner.ID> = []
    /// Whether this Chalk is as new as the one that wrote the `newer` workouts.
    var readsNewer = false
    var hasExpiredTokens = false
    var batchSize = 400
    /// These calls fail until removed.
    var failures: [Call: SharingError] = [:]
    /// Uploads are stored, but the connection ends before Chalk hears of it.
    var losesAnswers = false
    /// Uploads fail with this once so many batches have arrived.
    var failsAfterBatches: (count: Int, error: SharingError)?

    private(set) var calls: [Call] = []
    private(set) var uploads: [(saved: [UUID], deleted: [UUID])] = []
    /// The tokens `changes` was called with.
    private(set) var tokens: [Data?] = []

    func count(_ call: Call) -> Int { calls.count { $0 == call } }

    // MARK: Stalling

    private var stalling: Set<Call> = []
    private var stalled: [Call: CheckedContinuation<Void, Never>] = [:]
    private var arrivals: [Call: CheckedContinuation<Void, Never>] = [:]

    /// The next call of this kind does not return until `release`, or until its task is cancelled.
    func stall(_ call: Call) { stalling.insert(call) }

    /// Waits until the call has arrived and stalls.
    func waitUntilStalled(_ call: Call) async {
        if stalled[call] == nil { await withCheckedContinuation { arrivals[call] = $0 } }
    }

    func release(_ call: Call) {
        stalling.remove(call)
        stalled.removeValue(forKey: call)?.resume()
    }

    private func receive(_ call: Call) async throws {
        calls.append(call)
        if stalling.remove(call) != nil {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled { return continuation.resume() }
                    stalled[call] = continuation
                    arrivals.removeValue(forKey: call)?.resume()
                }
            } onCancel: {
                Task { @MainActor in self.release(call) }
            }
            try Task.checkCancellation()
        } else {
            // Like the real one, it never answers at once.
            await Task.yield()
        }
        if let error = failures[call] { throw error }
    }

    // MARK: SharingCloud
    // `@MainActor` again, because the protocol's functions are `nonisolated`.

    @MainActor func accountID() async throws -> String {
        try await receive(.accountID)
        return account
    }

    @MainActor func ownZone() async throws -> OwnZone {
        try await receive(.ownZone)
        guard let zone = zones[account] else { return .missing }
        return zone.isShared ? .shared(share) : .withoutShare
    }

    @MainActor func startSharing() async throws -> OwnShare {
        try await receive(.start)
        if zones[account]?.isShared != true { zones[account] = Zone() }
        return share
    }

    @MainActor func stopSharing() async throws {
        try await receive(.stop)
        zones[account] = nil
    }

    @MainActor func upload(
        _ copies: [SharedCopy], deleting ids: [UUID],
        didStore: @Sendable (_ saved: [SharedCopy], _ deleted: [UUID]) async -> Void
    ) async throws {
        try await receive(.upload)
        var saves = copies[...]
        var deletes = ids[...]
        var batches = 0
        while !saves.isEmpty || !deletes.isEmpty {
            guard zones[account] != nil else { throw SharingError.notShared }
            if let failsAfterBatches, batches == failsAfterBatches.count { throw failsAfterBatches.error }
            let saved = Array(saves.prefix(batchSize))
            let deleted = Array(deletes.prefix(batchSize - saved.count))
            saves = saves.dropFirst(saved.count)
            deletes = deletes.dropFirst(deleted.count)
            for copy in saved { zones[account]?.copies[copy.id] = copy.data }
            for id in deleted { zones[account]?.copies[id] = nil }
            uploads.append((saved.map(\.id), deleted))
            batches += 1
            if losesAnswers { throw SharingError.offline }
            await didStore(saved, deleted)
        }
    }

    @MainActor func accept(_ invitation: SharingInvitation) async throws {
        try await receive(.accept)
        guard case .sample(let partner) = invitation else { return }
        if !sharers.contains(where: { $0.partner.id == partner.id }) { sharers.append(Sharer(partner: partner)) }
    }

    @MainActor func partners() async throws -> [Partner] {
        try await receive(.partners)
        return sharers.map(\.partner).filter { !unlisted.contains($0.id) }
    }

    @MainActor func changes(from partner: Partner.ID, since token: Data?) async throws -> PartnerChanges {
        tokens.append(token)
        try await receive(.changes)
        guard let sharer = sharers.first(where: { $0.partner.id == partner }) else { throw SharingError.accessRemoved }
        let start = hasExpiredTokens ? nil : token.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
        var changes = PartnerChanges(
            isComplete: start == nil, workouts: [], deleted: [], unreadable: [],
            token: Data("\(sharer.history.count)".utf8))
        for entry in sharer.history.dropFirst(start ?? 0) {
            switch entry {
            case .workout(let workout): changes.workouts.append(workout)
            case .newer(let workout):
                if readsNewer { changes.workouts.append(workout) } else { changes.unreadable.append(workout.id) }
            case .deleted(let id):
                changes.workouts.removeAll { $0.id == id }
                if start != nil { changes.deleted.append(id) }
            }
        }
        return changes
    }

    @MainActor func leave(_ partner: Partner.ID) async throws {
        try await receive(.leave)
        sharers.removeAll { $0.partner.id == partner }
    }

    private var share: OwnShare {
        OwnShare(
            participants: [.init(id: "sam", name: "Sam", hasAccepted: true)],
            share: CKShare(recordZoneID: CKRecordZone.ID(zoneName: "Test")))
    }
}
