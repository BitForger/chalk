import CloudKit
import Foundation

/// Something that is saved as one record.
nonisolated protocol Uploadable: Sendable {
    associatedtype ID: Hashable, Sendable
    var id: ID { get }
    /// Roughly, with the record's name and fields.
    var uploadBytes: Int { get }
}

/// What is sent to iCloud in one request.
nonisolated struct UploadBatch<Value: Uploadable>: Sendable {
    enum Item: Sendable {
        case save(Value)
        case delete(Value.ID)

        var id: Value.ID {
            switch self {
            case .save(let value): value.id
            case .delete(let id): id
            }
        }

        /// Roughly, with the record's name and fields.
        var bytes: Int {
            switch self {
            case .save(let value): value.uploadBytes
            case .delete: 100
            }
        }
    }

    /// Half of what CloudKit accepts in one request, 400 records and 2 MB. Its limits can change.
    static var maximumCount: Int { 200 }
    static var maximumBytes: Int { 1_000_000 }

    var items: [Item]

    var saves: [Value] {
        items.compactMap { if case .save(let value) = $0 { value } else { nil } }
    }

    var deletions: [Value.ID] {
        items.compactMap { if case .delete(let id) = $0 { id } else { nil } }
    }

    var halves: [UploadBatch] {
        let middle = items.count / 2
        return [UploadBatch(items: Array(items[..<middle])), UploadBatch(items: Array(items[middle...]))]
            .filter { !$0.items.isEmpty }
    }

    /// Something too large for any batch gets its own.
    static func batches(
        of items: [Item], maximumCount: Int = Self.maximumCount, maximumBytes: Int = Self.maximumBytes
    ) -> [UploadBatch] {
        var batches: [UploadBatch] = []
        var bytes = 0
        for item in items {
            bytes += item.bytes
            if let last = batches.last, last.items.count < maximumCount, bytes <= maximumBytes {
                batches[batches.count - 1].items.append(item)
            } else {
                batches.append(UploadBatch(items: [item]))
                bytes = item.bytes
            }
        }
        return batches
    }
}

nonisolated extension UploadBatch: Equatable where Value: Equatable {}
nonisolated extension UploadBatch.Item: Equatable where Value: Equatable {}

// MARK: - Sending

nonisolated extension UploadBatch {
    /// What became of each item.
    struct Outcome: Sendable {
        var stored: Set<Value.ID> = []
        /// Turned down for a reason `send` takes care of itself: neither stored nor a failure.
        var refused: Set<Value.ID> = []
        var failures: [Value.ID: any Error] = [:]
    }

    /// Sends everything and reports each batch that arrived. What failed for one item is thrown at the end, so that
    /// it does not hold back the others. What would fail for all of them is thrown at once.
    static func upload(
        _ saves: [Value], deleting ids: [Value.ID],
        didStore: (_ saved: [Value], _ deleted: [Value.ID]) async -> Void,
        send: (UploadBatch) async throws -> Outcome
    ) async throws {
        // Deletions first: they still work when the user's iCloud storage is full.
        var waiting = batches(of: ids.map(Item.delete) + saves.map(Item.save))
        var failures: [any Error] = []
        while !waiting.isEmpty {
            try Task.checkCancellation()
            let batch = waiting.removeFirst()
            let outcome: Outcome
            do {
                outcome = try await send(batch)
            } catch let error as CKError where error.code == .limitExceeded {
                outcome = Outcome(failures: Dictionary(batch.items.map { ($0.id, error) }) { first, _ in first })
            } catch {
                throw SharingError.mapped(error, zone: .own)
            }

            let stored = UploadBatch(items: batch.items.filter { outcome.stored.contains($0.id) })
            if !stored.items.isEmpty { await didStore(stored.saves, stored.deletions) }

            var tooMuch = UploadBatch(items: [])
            var failed: [any Error] = []
            for item in batch.items where !outcome.stored.contains(item.id) && !outcome.refused.contains(item.id) {
                let error = outcome.failures[item.id] ?? CKError(.internalError)
                if batch.items.count > 1, (error as? CKError)?.code == .limitExceeded {
                    tooMuch.items.append(item)
                } else {
                    failed.append(error)
                }
            }
            waiting.insert(contentsOf: tooMuch.halves, at: 0)
            guard let error = SharingError.mostTelling(of: failed, zone: .own) else { continue }
            guard case SharingError.failed = error else { throw error }
            failures.append(error)
        }
        if let error = SharingError.mostTelling(of: failures, zone: .own) { throw error }
    }
}

nonisolated extension UploadBatch.Outcome {
    /// `item` tells which item a record is, `nil` for a record that is none.
    init(
        saves: [CKRecord.ID: Result<CKRecord, any Error>], deletions: [CKRecord.ID: Result<Void, any Error>],
        item: (CKRecord.ID) -> Value.ID?
    ) {
        for (record, result) in saves {
            if let id = item(record) { add(id, error: result.failure) }
        }
        for (record, result) in deletions {
            // Already gone is what was asked for. A missing zone is not: then the zone was deleted.
            let isGone = (result.failure as? CKError)?.code == .unknownItem
            if let id = item(record) { add(id, error: isGone ? nil : result.failure) }
        }
    }

    private mutating func add(_ id: Value.ID, error: (any Error)?) {
        if let error { failures[id] = error } else { stored.insert(id) }
    }
}

private nonisolated extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { error } else { nil }
    }
}
