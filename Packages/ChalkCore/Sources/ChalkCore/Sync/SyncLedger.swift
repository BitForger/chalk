import Foundation

/// What this device and one iCloud account's data have agreed on, and what has changed here since.
///
/// It is saved next to the store, so that a device backup never brings back one without the other.
public struct SyncLedger: Codable, Equatable, Sendable {
    public let accountID: String
    /// Identifies the zone the entries are about.
    public private(set) var epoch: String?
    /// Items a newer Chalk wrote. Left alone on both sides until they can be read or are deleted.
    public internal(set) var unreadable: Set<SyncKey> = []
    /// Where the last fetch that was applied in full ended.
    private var token: Data?
    private var appVersion: String?

    var entries: [SyncKey: Entry] = [:]
    /// Differences to the entries, by when they were first seen.
    var edits: [SyncKey: Edit] = [:]
    /// What is being applied, as the entry it will be. Without this, a pass that ends after storing an item and
    /// before noting it would take the item for an edit made here, which could beat a newer one.
    var arriving: [SyncKey: Agreement] = [:]

    enum Entry: Codable, Equatable, Sendable {
        case agreed(Agreement)
        /// Sent, but iCloud has not answered. `over` is what it held when this was sent, `nil` for nothing.
        case sent(String, over: Agreement?)

        /// What iCloud was last known to hold.
        var agreement: Agreement? {
            switch self {
            case .agreed(let agreement): agreement
            case .sent(_, let over): over
            }
        }
    }

    /// One item that iCloud holds: its digest there, and as it is here. Two digests, because another version of
    /// Chalk may write the same item differently, and that must not send it back and forth.
    struct Agreement: Codable, Equatable, Sendable {
        var local: String
        var remote: String
    }

    struct Edit: Codable, Equatable, Sendable {
        var digest: String
        var noticedAt: Date
    }

    public init(accountID: String) {
        self.accountID = accountID
    }

    /// The token to fetch changes with. `nil` means fetching everything: at first, and after an update, since
    /// this version may read what the last one could not.
    public func token(appVersion: String) -> Data? {
        appVersion == self.appVersion ? token : nil
    }

    /// Call once every change of a fetch has been applied. Not before: what was skipped must be fetched again.
    public mutating func didRead(upTo token: Data, appVersion: String) {
        self.token = token
        self.appVersion = appVersion
    }

    /// Forgets everything if the zone was made anew, so that the next pass is a first one.
    public mutating func startOver(epoch: String) {
        guard epoch != self.epoch else { return }
        self = SyncLedger(accountID: accountID)
        self.epoch = epoch
    }

    /// Records when each difference was first seen, which decides between two edits of one item. Call when
    /// something was changed here, also while offline. `merge` does it too.
    /// - Parameter local: Every document here.
    public mutating func noteEdits(_ local: [SyncDocument], at now: Date) {
        var noticed: [SyncKey: Edit] = [:]
        for document in local {
            let key = document.key
            if let arrival = arriving[key], arrival.local == document.digest { settle(key, .agreed(arrival)) }
            switch entries[key] {
            case .agreed(let agreement) where agreement.local == document.digest: continue
            // As it was sent. A time noted before it was sent stays.
            case .sent(let digest, _) where digest == document.digest && edits[key] == nil: continue
            // Before the first pass is through, nothing counts as newer than what iCloud holds.
            case nil where token == nil: continue
            default: break
            }
            let earlier = edits[key].flatMap { $0.digest == document.digest ? $0 : nil }
            noticed[key] = earlier ?? Edit(digest: document.digest, noticedAt: now)
        }
        edits = noticed
    }

    /// Call after every batch that arrived, and save.
    public mutating func didStore(saved: [SyncDocument], deleted: [SyncKey]) {
        for document in saved {
            settle(document.key, .agreed(Agreement(local: document.digest, remote: document.digest)))
        }
        for key in deleted { settle(key, nil) }
    }

    /// Call after every chunk that was applied, with what `applySynced` returned, and save.
    public mutating func didApply(_ changes: [SyncChange], digests: [SyncKey: String?]) {
        for change in changes {
            // Skipped.
            guard let digest = digests[change.key] else { continue }
            if let document = change.document, let digest {
                settle(change.key, .agreed(Agreement(local: digest, remote: document.digest)))
            } else {
                // Still in iCloud: kept as known and deleted here, so that it is deleted there too.
                settle(change.key, change.remote.map { .agreed(Agreement(local: $0, remote: $0)) })
            }
        }
    }

    /// Leaves the edit noted, since it may be one made during an upload or just after an apply. `noteEdits`
    /// drops it if it is no difference any more.
    mutating func settle(_ key: SyncKey, _ entry: Entry?) {
        entries[key] = entry
        arriving[key] = nil
    }
}
