import Foundation

/// What this device has uploaded, and to whose iCloud account.
///
/// Each device keeps its own, because the user's iPhone and iPad can hold different histories: a copy that is not
/// listed here belongs to another device and is left alone.
public struct SharingLedger: Codable, Equatable, Sendable {
    public let accountID: String
    /// The digest of each uploaded copy, by workout ID.
    public private(set) var uploaded: [UUID: String] = [:]

    public init(accountID: String) {
        self.accountID = accountID
    }

    /// What is left to do so that iCloud holds `copies`, which must be all of them.
    public func changes(to copies: [SharedCopy]) -> Changes {
        let current = Set(copies.map(\.id))
        return Changes(
            saves: copies.filter { uploaded[$0.id] != $0.digest },
            deletions: uploaded.keys.filter { !current.contains($0) }.sorted())
    }

    /// Call after every batch that arrived, so that an interrupted upload carries on where it stopped.
    public mutating func didStore(saved: [SharedCopy], deleted: [UUID]) {
        for copy in saved { uploaded[copy.id] = copy.digest }
        for id in deleted { uploaded[id] = nil }
    }

    public struct Changes: Equatable, Sendable {
        /// New and edited workouts, in the order of the copies.
        public var saves: [SharedCopy]
        public var deletions: [UUID]

        public var isEmpty: Bool { saves.isEmpty && deletions.isEmpty }
    }
}
