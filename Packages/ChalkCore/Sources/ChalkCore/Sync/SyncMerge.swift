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

/// What one pass has to do.
public struct SyncPlan: Equatable, Sendable {
    public var changes: [SyncChange] = []
    public var uploads: [SyncRecord] = []
    public var deletions: [SyncKey] = []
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
        ledger.noteEdits(local, at: now)
        // What has not arrived by now is decided anew.
        ledger.arriving = [:]
        let arrived = Set(fetched.records.map(\.document.key)).union(fetched.deleted)
        ledger.unreadable = (fetched.isComplete ? [] : unreadable.subtracting(arrived)).union(fetched.unreadable)

        let here = Dictionary(local.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let there = Dictionary(fetched.records.map { ($0.document.key, $0) }, uniquingKeysWith: { _, last in last })
        let keys = Set(here.keys).union(there.keys).union(ledger.entries.keys).union(fetched.deleted)
            .subtracting(ledger.unreadable)

        var outcomes: [SyncKey: Outcome] = [:]
        for key in keys {
            let entry = ledger.entries[key]
            let mine: Here = if let document = here[key] {
                entry?.local == document.digest ? .unchanged(document) : .changed(document)
            } else {
                .missing
            }
            let theirs: There = if let record = there[key] {
                record.document.digest == entry?.remote ? .same : .news(record)
            } else if fetched.deleted.contains(key) || (fetched.isComplete && entry?.local != nil) {
                // One that was only sent may never have arrived.
                .gone
            } else {
                .same
            }

            outcomes[key] = switch (mine, theirs) {
            case (.unchanged(let document), .same): .keep(document)
            case (.unchanged(let document), .news(let record)):
                record.holds(document) ? .agreed(document, record.document) : .save(record.document)
            case (.unchanged, .gone): .delete
            // Also what was never in iCloud, and what was edited here but deleted elsewhere: an edit beats
            // a deletion.
            case (.changed(let document), .same), (.changed(let document), .gone): .upload(document)
            case (.changed(let document), .news(let record)):
                if record.holds(document) {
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

        var plan = SyncPlan(ledger: ledger)
        for (key, outcome) in outcomes.sorted(by: { $0.key < $1.key }) {
            let expected = here[key]?.digest
            switch outcome {
            case .nothing, .keep:
                break
            case .agreed(let document, let remote):
                plan.ledger.settle(key, .agreed(local: document.digest, remote: remote.digest))
            case .upload(let document):
                plan.uploads.append(SyncRecord(document: document, changedAt: ledger.edits[key]?.noticedAt ?? now))
                plan.ledger.entries[key] = .sent(document.digest)
            case .save(let document):
                plan.changes.append(SyncChange(key: key, document: document, expected: expected, remote: nil))
                plan.ledger.arriving[key] = Arrival(local: document.storedDigest, remote: document.digest)
            case .delete:
                plan.changes.append(SyncChange(key: key, document: nil, expected: expected, remote: nil))
            case .deleteRemotely:
                plan.deletions.append(key)
            case .forget:
                plan.ledger.settle(key, nil)
            case .removeCopy:
                let remote = there[key]?.document.digest ?? ledger.entries[key]?.remote
                if expected != nil {
                    plan.changes.append(SyncChange(key: key, document: nil, expected: expected, remote: remote))
                }
                guard let remote else { continue }
                plan.deletions.append(key)
                // Remembered, so that a deletion that does not arrive is tried again.
                if expected == nil { plan.ledger.entries[key] = .agreed(local: remote, remote: remote) }
            }
        }
        return plan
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
    /// Whether this is what `local` is, even if another version of Chalk wrote it.
    func holds(_ local: SyncDocument) -> Bool {
        document.digest == local.digest || document.storedDigest == local.digest
    }
}
