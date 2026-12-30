import ChalkCore
import CloudKit
import Foundation

/// What is sent to iCloud in one request.
nonisolated struct UploadBatch: Equatable, Sendable {
    enum Item: Equatable, Sendable {
        case save(SharedCopy)
        case delete(UUID)

        var id: UUID {
            switch self {
            case .save(let copy): copy.id
            case .delete(let id): id
            }
        }

        /// Roughly, with the record's name and fields.
        var bytes: Int {
            switch self {
            case .save(let copy): copy.data.count + 500
            case .delete: 100
            }
        }
    }

    /// Half of what CloudKit accepts in one request, 400 records and 2 MB. Its limits can change.
    static let maximumCount = 200
    static let maximumBytes = 1_000_000

    var items: [Item]

    var copies: [SharedCopy] {
        items.compactMap { if case .save(let copy) = $0 { copy } else { nil } }
    }

    var deletions: [UUID] {
        items.compactMap { if case .delete(let id) = $0 { id } else { nil } }
    }

    var halves: [UploadBatch] {
        let middle = items.count / 2
        return [UploadBatch(items: Array(items[..<middle])), UploadBatch(items: Array(items[middle...]))]
            .filter { !$0.items.isEmpty }
    }

    /// Something too large for any batch gets its own.
    static func batches(
        of items: [Item], maximumCount: Int = maximumCount, maximumBytes: Int = maximumBytes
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

// MARK: - Sending

nonisolated extension UploadBatch {
    /// What became of each item.
    struct Outcome: Sendable {
        var stored: Set<UUID> = []
        var failures: [UUID: any Error] = [:]
    }

    /// Sends everything and reports each batch that arrived. What failed for one workout is thrown at the end, so that
    /// it does not hold back the others. What would fail for all of them is thrown at once.
    static func upload(
        _ copies: [SharedCopy], deleting ids: [UUID],
        didStore: (_ saved: [SharedCopy], _ deleted: [UUID]) async -> Void,
        send: (UploadBatch) async throws -> Outcome
    ) async throws {
        // Deletions first: they still work when the user's iCloud storage is full.
        var waiting = batches(of: ids.map(Item.delete) + copies.map(Item.save))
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
            if !stored.items.isEmpty { await didStore(stored.copies, stored.deletions) }

            var tooMuch = UploadBatch(items: [])
            var failed: [any Error] = []
            for item in batch.items where !outcome.stored.contains(item.id) {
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
    init(
        saves: [CKRecord.ID: Result<CKRecord, any Error>], deletions: [CKRecord.ID: Result<Void, any Error>]
    ) {
        for (id, result) in saves { add(id, error: result.failure) }
        for (id, result) in deletions {
            // Already gone is what was asked for. A missing zone is not: then sharing has ended.
            let isGone = (result.failure as? CKError)?.code == .unknownItem
            add(id, error: isGone ? nil : result.failure)
        }
    }

    private mutating func add(_ id: CKRecord.ID, error: (any Error)?) {
        guard let id = UUID(uuidString: id.recordName) else { return }
        if let error { failures[id] = error } else { stored.insert(id) }
    }
}

private nonisolated extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { error } else { nil }
    }
}
