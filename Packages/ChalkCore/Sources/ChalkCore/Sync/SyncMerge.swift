import Foundation

/// A document as iCloud holds it, or is about to.
public struct SyncRecord: Equatable, Sendable {
    public var document: SyncDocument
    /// When the edit it carries was noticed.
    public var changedAt: Date

    public init(document: SyncDocument, changedAt: Date) {
        self.document = document
        self.changedAt = changedAt
    }
}

/// What has changed in iCloud since the token, or everything it holds.
public struct SyncFetch: Equatable, Sendable {
    /// Whether this is everything, so that what is missing has been deleted.
    public var isComplete: Bool
    public var records: [SyncRecord]
    /// A key that also has a record was made again, and counts as that.
    public var deleted: Set<SyncKey>
    /// Records of a newer Chalk.
    public var unreadable: Set<SyncKey>

    public init(
        isComplete: Bool, records: [SyncRecord] = [], deleted: Set<SyncKey> = [], unreadable: Set<SyncKey> = []
    ) {
        self.isComplete = isComplete
        self.records = records
        self.deleted = deleted
        self.unreadable = unreadable
    }
}

/// Something to do to the local store.
public struct SyncChange: Equatable, Sendable {
    public let key: SyncKey
    /// `nil` deletes the item.
    public let document: SyncDocument?
    /// The digest it had when this was decided, `nil` if it was not here. Applied only if that still holds.
    public let expected: String?
    /// For a deletion, the digest of what iCloud still holds.
    let remote: String?
}

/// A record to save in iCloud over the one that was there at the fetch, and over no other.
public struct SyncUpload: Equatable, Sendable {
    public let record: SyncRecord
    /// The digest of the record to save over, `nil` if there was none.
    public let replacing: String?
}

/// A record to delete from iCloud, if it is still the one that was there at the fetch.
public struct SyncDeletion: Equatable, Sendable {
    public let key: SyncKey
    public let expected: String
}

/// What one pass has to do.
public struct SyncPlan: Equatable, Sendable {
    public var changes: [SyncChange] = []
    public var uploads: [SyncUpload] = []
    public var deletions: [SyncDeletion] = []
    /// With everything noted that needs none of the above. Save it before applying or sending anything: it
    /// lists the uploads as sent, and an answer can get lost after iCloud has stored one.
    public var ledger: SyncLedger

    public var isEmpty: Bool { changes.isEmpty && uploads.isEmpty && deletions.isEmpty }
}

extension SyncLedger {
    private enum Here {
        /// Not known to be what iCloud holds.
        case changed(SyncDocument)
        case unchanged(SyncDocument)
        case missing
    }

    private enum There {
        /// Nothing new.
        case same
        case news(SyncRecord)
        case gone
    }

    private enum Outcome {
        case nothing
        case keep(SyncDocument)
        case agreed(SyncDocument, SyncDocument)
        case upload(SyncDocument)
        case save(SyncDocument)
        case delete
        case deleteRemotely
        case forget
        /// Another copy of the same imported workout stays.
        case removeCopy

        /// The item as it will be here, if it will be here.
        var remaining: SyncDocument? {
            switch self {
            case .keep(let document), .agreed(let document, _), .upload(let document), .save(let document): document
            case .nothing, .delete, .deleteRemotely, .forget, .removeCopy: nil
            }
        }
    }

    /// Decides what to do, changing nothing.
    /// - Parameters:
    ///   - local: Every document here.
    ///   - inProgress: The workout in progress. It has no document, which must not count as deleted.
    public func merge(
        _ local: [SyncDocument], with fetched: SyncFetch, inProgress: UUID?, now: Date
    ) -> SyncPlan {
        var ledger = self
        // Before what was sent is resolved: a version sent without a noted time must not get one now.
        ledger.noteEdits(local, at: now)
        // What has not arrived by now is decided anew.
        ledger.arriving = [:]
        let arrived = Set(fetched.records.map(\.document.key)).union(fetched.deleted)
        ledger.unreadable = (fetched.isComplete ? [] : unreadable.subtracting(arrived)).union(fetched.unreadable)

        let here = Dictionary(local.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let there = Dictionary(fetched.records.map { ($0.document.key, $0) }, uniquingKeysWith: { _, last in last })
        ledger.resolveSent(there)
        let keys = Set(here.keys).union(there.keys).union(ledger.entries.keys).union(fetched.deleted)
            .subtracting(ledger.unreadable)

        var outcomes: [SyncKey: Outcome] = [:]
        for key in keys {
            let agreed = ledger.entries[key]?.agreement
            let mine: Here = if let document = here[key] {
                agreed?.local == document.digest ? .unchanged(document) : .changed(document)
            } else {
                .missing
            }
            let theirs: There = if let record = there[key] {
                record.document.digest == agreed?.remote ? .same : .news(record)
            } else if fetched.deleted.contains(key) || (fetched.isComplete && agreed != nil) {
                .gone
            } else {
                .same
            }

            outcomes[key] = switch (mine, theirs) {
            case (.unchanged(let document), .same): .keep(document)
            case (.unchanged(let document), .news(let record)):
                record.holds(document.digest) ? .agreed(document, record.document) : .save(record.document)
            case (.unchanged, .gone): .delete
            // Also what was never in iCloud, and what was edited here but deleted elsewhere: an edit beats
            // a deletion.
            case (.changed(let document), .same), (.changed(let document), .gone): .upload(document)
            case (.changed(let document), .news(let record)):
                if record.holds(document.digest) {
                    .agreed(document, record.document)
                } else {
                    ledger.isNewer(document, than: record) ? .upload(document) : .save(record.document)
                }
            case (.missing, .same): key == inProgress.map(SyncKey.workout) ? .nothing : .deleteRemotely
            case (.missing, .news(let record)): .save(record.document)
            case (.missing, .gone): .forget
            }
        }
        Self.removeCopiesOfImports(&outcomes)

        /// What iCloud holds of an item as of this fetch.
        func held(_ key: SyncKey) -> Agreement? {
            let agreed = ledger.entries[key]?.agreement
            if let document = there[key]?.document {
                return document.digest == agreed?.remote
                    ? agreed : Agreement(local: document.storedDigest, remote: document.digest)
            }
            return fetched.isComplete || fetched.deleted.contains(key) ? nil : agreed
        }

        var plan = SyncPlan(ledger: ledger)
        for (key, outcome) in outcomes.sorted(by: { $0.key < $1.key }) {
            let expected = here[key]?.digest
            switch outcome {
            case .nothing, .keep:
                break
            case .agreed(let document, let remote):
                plan.ledger.settle(key, .agreed(Agreement(local: document.digest, remote: remote.digest)))
            case .upload(let document):
                let record = SyncRecord(document: document, changedAt: ledger.edits[key]?.noticedAt ?? now)
                // Over what is seen now, not what was agreed: a record that lost is not fetched again.
                let over = held(key)
                plan.uploads.append(SyncUpload(record: record, replacing: over?.remote))
                plan.ledger.entries[key] = .sent(document.digest, over: over)
            case .save(let document):
                plan.changes.append(SyncChange(key: key, document: document, expected: expected, remote: nil))
                plan.ledger.arriving[key] = Agreement(local: document.storedDigest, remote: document.digest)
            case .delete:
                plan.changes.append(SyncChange(key: key, document: nil, expected: expected, remote: nil))
            case .deleteRemotely:
                if let gone = held(key) { plan.deletions.append(SyncDeletion(key: key, expected: gone.remote)) }
            case .forget:
                plan.ledger.settle(key, nil)
            case .removeCopy:
                let copy = held(key)
                if expected != nil {
                    plan.changes.append(
                        SyncChange(key: key, document: nil, expected: expected, remote: copy?.remote))
                }
                guard let copy else { continue }
                plan.deletions.append(SyncDeletion(key: key, expected: copy.remote))
                // Remembered, so that a deletion that does not arrive is tried again.
                if expected == nil { plan.ledger.entries[key] = .agreed(copy) }
            }
        }
        return plan
    }

    /// What was sent has arrived if the record holds it. If not, it never did or has been replaced since, and
    /// iCloud holds what it held before, unless the fetch says otherwise.
    private mutating func resolveSent(_ records: [SyncKey: SyncRecord]) {
        for (key, entry) in entries {
            guard case .sent(let digest, let over) = entry, !unreadable.contains(key) else { continue }
            if let record = records[key], record.holds(digest) {
                entries[key] = .agreed(Agreement(local: digest, remote: record.document.digest))
            } else {
                entries[key] = over.map(Entry.agreed)
            }
        }
    }

    /// Whether the edit made here beats the one in iCloud. Both devices must decide alike.
    private func isNewer(_ document: SyncDocument, than record: SyncRecord) -> Bool {
        // Without a time of its own, on a first pass, what iCloud holds wins.
        guard let mine = document.editedAt ?? edits[document.key]?.noticedAt else { return false }
        let theirs = record.document.editedAt ?? record.changedAt
        return mine == theirs ? document.digest > record.document.digest : mine > theirs
    }

    /// The same file imported on two devices gives two workouts with one `importID`. Every device keeps the one
    /// with the smaller ID.
    private static func removeCopiesOfImports(_ outcomes: inout [SyncKey: Outcome]) {
        let imported = outcomes.compactMap { key, outcome in
            outcome.remaining?.importID.map { (importID: $0, key: key) }
        }
        for copies in Dictionary(grouping: imported, by: \.importID).values {
            for copy in copies.map(\.key).sorted().dropFirst() { outcomes[copy] = .removeCopy }
        }
    }
}

private extension SyncRecord {
    /// Whether this is the item with this digest, even if another version of Chalk wrote it.
    func holds(_ digest: String) -> Bool {
        document.digest == digest || document.storedDigest == digest
    }
}
