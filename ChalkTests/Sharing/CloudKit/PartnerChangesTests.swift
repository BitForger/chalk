import ChalkCore
import CloudKit
import Foundation
import Testing
@testable import Chalk

@Suite struct PartnerChangesTests {
    typealias Page = PartnerChanges.Page<Int>

    func page(_ records: [CKRecord] = [], deleted: [UUID] = [], token: Int, moreComing: Bool = false) -> Page {
        Page(records: records, deleted: deleted, token: token, moreComing: moreComing)
    }

    @Test func readsAllPages() async throws {
        let (old, new) = (SharingSamples.workout(startedAt: 0), SharingSamples.workout(startedAt: 9))
        let gone = UUID()
        var asked: [Int?] = []
        let (changes, token) = try await PartnerChanges.collectPages(since: Int?.none) { token in
            asked.append(token)
            return token == nil
                ? page([try SharingSamples.record(old)], token: 1, moreComing: true)
                : page([try SharingSamples.record(new)], deleted: [gone], token: 2)
        }
        #expect(asked == [nil, 1] && token == 2)
        #expect(changes.isComplete && changes.workouts == [new, old])
        #expect(changes.deleted == [gone] && changes.unreadable.isEmpty)
    }

    @Test func onlyAdditionsWithAToken() async throws {
        let (changes, _) = try await PartnerChanges.collectPages(since: 5) { _ in page(token: 6) }
        #expect(!changes.isComplete && changes.workouts.isEmpty)
    }

    @Test func aLaterPageWins() async throws {
        let (edited, deleted, restored) = (UUID(), UUID(), UUID())
        let pages = [
            page(
                [
                    try SharingSamples.record(SharingSamples.workout(edited, title: "Before")),
                    try SharingSamples.record(SharingSamples.workout(deleted)),
                ], deleted: [restored], token: 1, moreComing: true),
            page(
                [
                    try SharingSamples.record(SharingSamples.workout(edited, title: "After")),
                    try SharingSamples.record(SharingSamples.workout(restored), version: 99),
                ], deleted: [deleted], token: 2),
        ]
        let (changes, _) = try await PartnerChanges.collectPages(since: Int?.none) { pages[$0 ?? 0] }
        #expect(changes.workouts.map(\.title) == ["After"])
        #expect(changes.deleted == [deleted] && changes.unreadable == [restored])
    }

    @Test func startsOverWhenTheTokenExpired() async throws {
        let workout = SharingSamples.workout()
        // Expires between two pages, so what the first one said must not count.
        let (changes, token) = try await PartnerChanges.collectPages(since: 5) { token in
            switch token {
            case 5: return page(deleted: [UUID()], token: 6, moreComing: true)
            case nil: return page([try SharingSamples.record(workout)], token: 1)
            default: throw CKError(.changeTokenExpired)
            }
        }
        #expect(changes.isComplete && changes.workouts == [workout] && changes.deleted.isEmpty && token == 1)
    }

    @Test func doesNotStartOverForever() async throws {
        var calls = 0
        await #expect(throws: CKError.self) {
            _ = try await PartnerChanges.collectPages(since: 5) { _ -> Page in
                calls += 1
                throw CKError(.changeTokenExpired)
            }
        }
        #expect(calls == 2)
    }

    @Test func ignoresTheShareAndUnknownRecords() async throws {
        let share = CKShare(recordZoneID: SharingSamples.zone)
        let other = CKRecord(recordType: "Other", recordID: SharedRecord.id(UUID(), in: SharingSamples.zone))
        let (changes, _) = try await PartnerChanges.collectPages(since: Int?.none) { _ in page([share, other], token: 1) }
        #expect(changes.workouts.isEmpty && changes.unreadable.isEmpty)
    }

    @Test func aDamagedTokenMeansStartingOver() {
        #expect(CKServerChangeToken.read(Data("damaged".utf8)) == nil)
    }
}
