import Foundation

/// What this device has uploaded, or tried to, and to whose iCloud account.
///
/// Each device keeps its own, because the user's iPhone and iPad can hold different histories: a copy that is not
/// listed here belongs to another device and is left alone.
public struct SharingLedger: Codable, Equatable, Sendable {
    public let accountID: String
    /// By workout ID.
    private var copies: [UUID: Copy] = [:]

    private enum Copy: Codable, Equatable, Sendable {
        /// Sent, but iCloud has not answered. It may hold this version, an earlier one or none.
        case sent
        case stored(digest: String)
    }

    public init(accountID: String) {
        self.accountID = accountID
    }

    /// What is left to do so that iCloud holds `copies`, which must be all of them.
    public func changes(to copies: [SharedCopy]) -> Changes {
        let current = Set(copies.map(\.id))
        return Changes(
            saves: copies.filter { self.copies[$0.id] != .stored(digest: $0.digest) },
            deletions: self.copies.keys.filter { !current.contains($0) }.sorted())
    }

    /// Call and save before sending. The answer can get lost after iCloud has stored a copy, and a copy that is not
    /// listed here would never be deleted.
    public mutating func willSend(_ changes: Changes) {
        for id in changes.saves.map(\.id) + changes.deletions { copies[id] = .sent }
    }

    /// Call after every batch that arrived, so that an interrupted upload carries on where it stopped.
    public mutating func didStore(saved: [SharedCopy], deleted: [UUID]) {
        for copy in saved { copies[copy.id] = .stored(digest: copy.digest) }
        for id in deleted { copies[id] = nil }
    }

    public struct Changes: Equatable, Sendable {
        /// New and edited workouts, in the order of the copies.
        public var saves: [SharedCopy]
        public var deletions: [UUID]

        public var isEmpty: Bool { saves.isEmpty && deletions.isEmpty }
    }
}
