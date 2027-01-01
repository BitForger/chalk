import ChalkCore
import CloudKit
import Foundation
import Testing
@testable import Chalk

@Suite struct UploadBatchTests {
    typealias Batch = UploadBatch<SharedCopy>

    /// Stands in for iCloud, and remembers what arrived.
    final class Server {
        var stored: [UUID] = []
        var deleted: [UUID] = []
        var requests: [Int] = []
        var reports = 0
    }

    let server = Server()

    func upload(
        _ copies: [SharedCopy], deleting ids: [UUID] = [],
        answer: (Batch) throws -> Batch.Outcome = { .init(stored: Set($0.items.map(\.id))) }
    ) async throws {
        try await Batch.upload(copies, deleting: ids) { saved, deleted in
            server.stored += saved.map(\.id)
            server.deleted += deleted
            server.reports += 1
        } send: { batch in
            server.requests.append(batch.items.count)
            return try answer(batch)
        }
    }

    // MARK: Splitting

    @Test func splitsByCount() {
        let items = (0..<5).map { _ in Batch.Item.save(SharingSamples.copy()) }
        let batches = Batch.batches(of: items, maximumCount: 2)
        #expect(batches.map(\.items.count) == [2, 2, 1])
        #expect(batches.flatMap(\.items) == items)
        #expect(Batch.batches(of: []).isEmpty)
    }

    @Test func splitsByBytes() {
        let sizes = [400, 400, 400, 5000, 10]
        let items = sizes.map { Batch.Item.save(SharingSamples.copy(bytes: $0)) }
        let batches = Batch.batches(of: items, maximumBytes: 2000)
        #expect(batches.map(\.items.count) == [2, 1, 1, 1])
        #expect(batches.flatMap(\.items) == items)
    }

    @Test func staysWithinCloudKitsLimits() {
        let items = (0..<1000).map { _ in Batch.Item.save(SharingSamples.copy(bytes: 20_000)) }
        for batch in Batch.batches(of: items) {
            #expect(batch.items.count <= 400)
            #expect(batch.saves.reduce(0) { $0 + $1.data.count } < 2_000_000)
        }
    }

    // MARK: Sending

    @Test func sendsNothingWhenThereIsNothing() async throws {
        try await upload([])
        #expect(server.requests.isEmpty && server.reports == 0)
    }

    @Test func reportsEachBatch() async throws {
        let copies = (0..<450).map { _ in SharingSamples.copy() }
        let gone = [UUID(), UUID()]
        try await upload(copies, deleting: gone)
        #expect(server.requests == [200, 200, 52] && server.reports == 3)
        #expect(server.stored == copies.map(\.id) && server.deleted == gone)
    }

    @Test func halvesWhatIsTooMuch() async throws {
        let copies = (0..<10).map { _ in SharingSamples.copy() }
        try await upload(copies) { batch in
            guard batch.items.count <= 3 else { throw CKError(.limitExceeded) }
            return .init(stored: Set(batch.items.map(\.id)))
        }
        #expect(server.requests == [10, 5, 2, 3, 5, 2, 3])
        #expect(server.stored == copies.map(\.id))
    }

    @Test func oneTooLargeCopyDoesNotStopTheOthers() async throws {
        let copies = (0..<5).map { _ in SharingSamples.copy() }
        await #expect(throws: SharingError.failed(code: 27)) {
            try await upload(copies) { batch in
                guard !batch.items.contains(where: { $0.id == copies[2].id }) else { throw CKError(.limitExceeded) }
                return .init(stored: Set(batch.items.map(\.id)))
            }
        }
        #expect(Set(server.stored) == Set(copies.map(\.id)).subtracting([copies[2].id]))
    }

    @Test func reportsOnlyWhatArrived() async throws {
        let copies = (0..<3).map { _ in SharingSamples.copy() }
        await #expect(throws: SharingError.failed(code: 12)) {
            try await upload(copies) { _ in
                .init(stored: [copies[0].id, copies[2].id], failures: [copies[1].id: CKError(.invalidArguments)])
            }
        }
        #expect(server.stored == [copies[0].id, copies[2].id])
    }

    @Test func anItemWithoutAnAnswerHasNotArrived() async throws {
        let copies = [SharingSamples.copy(), SharingSamples.copy()]
        await #expect(throws: SharingError.failed(code: 1)) {
            try await upload(copies) { _ in .init(stored: [copies[0].id]) }
        }
        #expect(server.stored == [copies[0].id])
    }

    @Test(arguments: [
        (CKError.Code.zoneNotFound, SharingError.notShared), (.quotaExceeded, .storageFull), (.networkFailure, .offline),
    ])
    func stopsAtOnceWhenAllWouldFail(code: CKError.Code, expected: SharingError) async throws {
        let copies = (0..<450).map { _ in SharingSamples.copy() }
        await #expect(throws: expected) {
            try await upload(copies) { batch in
                .init(
                    stored: [batch.items[0].id],
                    failures: Dictionary(uniqueKeysWithValues: batch.items.dropFirst().map { ($0.id, CKError(code)) }))
            }
        }
        #expect(server.requests == [200] && server.stored == [copies[0].id])

        await #expect(throws: expected) { try await upload(copies) { _ in throw CKError(code) } }
        #expect(server.requests == [200, 200] && server.reports == 1)
    }

    @Test func cancellationIsNotAFailure() async throws {
        await #expect(throws: CancellationError.self) {
            try await upload([SharingSamples.copy()]) { _ in throw CKError(.operationCancelled) }
        }
    }

    // MARK: Other items

    private struct Note: Uploadable {
        let id: String
        var uploadBytes: Int { 10 }
    }

    @Test func whatIsRefusedIsNeitherStoredNorAFailure() async throws {
        var reported: [String] = []
        func send(_ ids: [String], invalid: Set<String> = []) async throws {
            try await UploadBatch.upload(ids.map(Note.init), deleting: []) { saved, _ in
                reported += saved.map(\.id)
            } send: { _ in
                .init(
                    stored: ["new"], refused: ["changed"],
                    failures: Dictionary(uniqueKeysWithValues: invalid.map { ($0, CKError(.invalidArguments)) }))
            }
        }
        try await send(["new", "changed"])
        await #expect(throws: SharingError.failed(code: 12)) {
            try await send(["new", "changed", "bad"], invalid: ["bad"])
        }
        #expect(reported == ["new", "new"])
    }

    // MARK: Results from CloudKit

    @Test func deletingWhatIsGoneSucceeds() {
        let (saved, refused, gone, deleted, noZone) = (UUID(), UUID(), UUID(), UUID(), UUID())
        func id(_ workout: UUID) -> CKRecord.ID { SharedRecord.id(workout, in: SharingSamples.zone) }
        let outcome = Batch.Outcome(
            saves: [
                id(saved): .success(CKRecord(recordType: SharedRecord.type, recordID: id(saved))),
                id(refused): .failure(CKError(.invalidArguments)),
            ],
            deletions: [
                id(deleted): .success(()), id(gone): .failure(CKError(.unknownItem)),
                id(noZone): .failure(CKError(.zoneNotFound)),
            ]
        ) { UUID(uuidString: $0.recordName) }
        #expect(outcome.stored == [saved, gone, deleted])
        #expect(Set(outcome.failures.keys) == [refused, noZone])
    }
}
