import Foundation
import Testing
@testable import ChalkCore

/// The merge table. Items are told apart by their titles.
@Suite struct SyncMergeTests {
    enum Known: Sendable { case none, agreed(String), sent(String) }
    enum Remote: Sendable { case none, deleted, record(String) }
    enum Result: Equatable, Sendable {
        case nothing, save(String), delete, upload(String), deleteRemotely
    }

    struct Row: Sendable, CustomTestStringConvertible {
        var known: Known
        var local: String?
        var remote: Remote
        var result: Result
        var testDescription: String { "\(known), here \(local ?? "-"), iCloud \(remote) → \(result)" }

        init(_ known: Known, _ local: String?, _ remote: Remote, _ result: Result) {
            (self.known, self.local, self.remote, self.result) = (known, local, remote, result)
        }
    }

    static func document(_ title: String) throws -> SyncDocument { try workoutDocument(1, title: title) }
    static let key = SyncKey.workout(fixedID(1))

    /// A ledger that has been through a pass.
    static func ledger(_ known: Known) throws -> SyncLedger {
        var ledger = SyncLedger(accountID: "me")
        ledger.didRead(upTo: Data([1]), appVersion: "1")
        switch known {
        case .none: break
        case .agreed(let title): ledger.didStore(saved: [try document(title)], deleted: [])
        case .sent(let title):
            ledger = ledger.merge([try document(title)], with: SyncFetch(isComplete: false)).ledger
        }
        return ledger
    }

    static func fetch(_ remote: Remote, changedAt: Date = syncDate) throws -> SyncFetch {
        switch remote {
        case .none: SyncFetch(isComplete: false)
        case .deleted: SyncFetch(isComplete: false, deleted: [key])
        case .record(let title):
            SyncFetch(isComplete: false, records: [SyncRecord(document: try document(title), changedAt: changedAt)])
        }
    }

    private func result(of plan: SyncPlan) throws -> Result {
        func title(_ document: SyncDocument) throws -> String {
            guard case .workout(let value) = try document.contents() else { return "" }
            return value.workout.title
        }
        #expect(plan.changes.count + plan.uploads.count + plan.deletions.count <= 1)
        if let change = plan.changes.first { return try change.document.map { .save(try title($0)) } ?? .delete }
        if let upload = plan.uploads.first { return .upload(try title(upload.document)) }
        return plan.deletions.isEmpty ? .nothing : .deleteRemotely
    }

    @Test(arguments: [
        Row(.none, nil, .record("r"), .save("r")),
        Row(.none, nil, .deleted, .nothing),
        Row(.none, "a", .none, .upload("a")),
        Row(.none, "a", .record("a"), .nothing),
        // Noticed now, after the record's time.
        Row(.none, "a", .record("r"), .upload("a")),
        Row(.none, "a", .deleted, .upload("a")),

        Row(.agreed("a"), "a", .none, .nothing),
        Row(.agreed("a"), "a", .record("a"), .nothing),
        Row(.agreed("a"), "a", .record("r"), .save("r")),
        Row(.agreed("a"), "a", .deleted, .delete),

        Row(.agreed("a"), "b", .none, .upload("b")),
        Row(.agreed("a"), "b", .record("a"), .upload("b")),
        Row(.agreed("a"), "b", .record("b"), .nothing),
        Row(.agreed("a"), "b", .record("r"), .upload("b")),
        Row(.agreed("a"), "b", .deleted, .upload("b")),

        Row(.agreed("a"), nil, .none, .deleteRemotely),
        Row(.agreed("a"), nil, .record("a"), .deleteRemotely),
        Row(.agreed("a"), nil, .record("r"), .save("r")),
        Row(.agreed("a"), nil, .deleted, .nothing),

        Row(.sent("d"), "a", .record("a"), .nothing),
        Row(.sent("d"), "d", .none, .upload("d")),
        Row(.sent("d"), "a", .none, .upload("a")),
        Row(.sent("d"), "a", .record("d"), .upload("a")),
        Row(.sent("d"), "a", .deleted, .upload("a")),
        Row(.sent("d"), nil, .none, .deleteRemotely),
        Row(.sent("d"), nil, .record("d"), .deleteRemotely),
        Row(.sent("d"), nil, .record("r"), .save("r")),
        Row(.sent("d"), nil, .deleted, .nothing),
    ])
    func table(row: Row) throws {
        let local = try row.local.map { [try Self.document($0)] } ?? []
        // The record is older than anything noticed in this pass.
        let plan = try Self.ledger(row.known)
            .merge(local, with: Self.fetch(row.remote, changedAt: syncDate - 60))
        #expect(try result(of: plan) == row.result)
        if let change = plan.changes.first { #expect(change.expected == local.first?.digest) }

        // Once it has all been done, there is nothing left to do.
        var ledger = plan.ledger
        var after = local
        if let change = plan.changes.first {
            ledger.didApply(plan.changes, digests: [change.key: change.document?.digest])
            after = change.document.map { [$0] } ?? []
        }
        ledger.didStore(saved: plan.uploads.map(\.document), deleted: plan.deletions)
        #expect(ledger.merge(after, with: SyncFetch(isComplete: false)).isEmpty)
    }

    // MARK: Newer wins

    /// Two devices edit one item. Whichever uploads first, both must end with the later edit.
    @Test(arguments: [true, false])
    func theLaterEditWinsOnBothDevices(earlierUploadsFirst: Bool) throws {
        var devices = try [(Self.document("earlier"), syncDate), (Self.document("later"), syncDate + 60)].map {
            var ledger = try Self.ledger(.agreed("a"))
            ledger.noteEdits([$0.0], at: $0.1)
            return (document: $0.0, ledger: ledger)
        }
        if !earlierUploadsFirst { devices.reverse() }
        let nothing = SyncFetch(isComplete: false)
        let first = devices[0].ledger.merge([devices[0].document], with: nothing, now: syncDate + 99)
        let sent = try #require(first.uploads.first)
        let second = devices[1].ledger.merge(
            [devices[1].document], with: SyncFetch(isComplete: false, records: [sent]), now: syncDate + 99)
        if earlierUploadsFirst {
            let answer = try #require(second.uploads.first)
            #expect(try answer.document == Self.document("later"))
            #expect(answer.changedAt == syncDate + 60)
            let last = first.ledger.merge(
                [devices[0].document], with: SyncFetch(isComplete: false, records: [answer]), now: syncDate + 99)
            #expect(try result(of: last) == .save("later"))
        } else {
            #expect(try result(of: second) == .save("later"))
        }
    }

    @Test(arguments: [("x", "y"), ("y", "x")])
    func editsAtTheSameTimeAreDecidedAlike(mine: String, theirs: String) throws {
        var ledger = try Self.ledger(.agreed("a"))
        ledger.noteEdits([try Self.document(mine)], at: syncDate)
        let plan = try ledger.merge(
            [Self.document(mine)], with: Self.fetch(.record(theirs), changedAt: syncDate), now: syncDate + 9)
        let greater = try [Self.document(mine), Self.document(theirs)].max { $0.digest < $1.digest }
        let kept = plan.uploads.first?.document ?? plan.changes.first?.document
        #expect(kept == greater)
    }

    @Test func onAFirstPassICloudWins() throws {
        var ledger = SyncLedger(accountID: "me")
        ledger.noteEdits([try Self.document("a")], at: syncDate + 99)
        let plan = try ledger.merge([Self.document("a")], with: Self.fetch(.record("r")), now: syncDate + 99)
        #expect(try result(of: plan) == .save("r"))
    }

    @Test(arguments: [(60.0, true), (-60.0, false)])
    func preferencesAreDecidedByWhenTheyWereSet(offset: TimeInterval, isMineNewer: Bool) throws {
        let mine = try preferenceDocument("mine", editedAt: syncDate + offset)
        let theirs = SyncRecord(document: try preferenceDocument("theirs"), changedAt: syncDate + 999)
        // Even on a first pass, and whatever the record says.
        let plan = SyncLedger(accountID: "me")
            .merge([mine], with: SyncFetch(isComplete: true, records: [theirs]))
        #expect(plan.uploads.map(\.document) == (isMineNewer ? [mine] : []))
        #expect(plan.changes.map(\.document) == (isMineNewer ? [] : [theirs.document]))
    }

    @Test func anEditKeepsTheTimeItWasFirstSeen() throws {
        let (first, second) = try (Self.document("b"), Self.document("c"))
        var ledger = try Self.ledger(.agreed("a"))
        func changedAt(_ document: SyncDocument, now: Date) -> Date? {
            ledger.merge([document], with: SyncFetch(isComplete: false), now: now).uploads.first?.changedAt
        }
        ledger.noteEdits([first], at: syncDate + 1)
        ledger.noteEdits([first], at: syncDate + 2)
        #expect(changedAt(first, now: syncDate + 9) == syncDate + 1)
        #expect(changedAt(second, now: syncDate + 9) == syncDate + 9)
        // Undone and done again is a new edit.
        ledger.noteEdits([try Self.document("a")], at: syncDate + 3)
        ledger.noteEdits([first], at: syncDate + 4)
        #expect(changedAt(first, now: syncDate + 9) == syncDate + 4)
        // Also one that has been sent and not answered.
        ledger = ledger.merge([first], with: SyncFetch(isComplete: false), now: syncDate + 9).ledger
        #expect(changedAt(first, now: syncDate + 99) == syncDate + 4)
    }

    // MARK: Fetching

    @Test func whatACompleteFetchLeavesOutWasDeleted() throws {
        let all = SyncFetch(isComplete: true)
        func plan(_ known: Known, _ local: String?) throws -> Result {
            try result(of: Self.ledger(known).merge(local.map { [try Self.document($0)] } ?? [], with: all))
        }
        #expect(try plan(.agreed("a"), "a") == .delete)
        #expect(try plan(.agreed("a"), "b") == .upload("b"))
        #expect(try plan(.agreed("a"), nil) == .nothing)
        // It may never have arrived.
        #expect(try plan(.sent("a"), "a") == .upload("a"))
        #expect(try plan(.sent("a"), nil) == .deleteRemotely)
    }

    @Test(arguments: [Known.none, .agreed("a"), .sent("a")], ["b", nil])
    func whatCannotBeReadIsLeftAloneOnBothSides(known: Known, local: String?) throws {
        let documents = try local.map { [try Self.document($0)] } ?? []
        let unreadable = SyncFetch(isComplete: false, unreadable: [Self.key])
        var ledger = try Self.ledger(known).merge(documents, with: unreadable).ledger
        #expect(ledger.unreadable == [Self.key])
        for fetch in [SyncFetch(isComplete: false), SyncFetch(isComplete: true, unreadable: [Self.key])] {
            let plan = ledger.merge(documents, with: fetch)
            #expect(plan.isEmpty)
            ledger = plan.ledger
        }
    }

    @Test func whatCanBeReadAgainIsTreatedAsUsual() throws {
        let unreadable = try Self.ledger(.agreed("a"))
            .merge([Self.document("a")], with: SyncFetch(isComplete: false, unreadable: [Self.key]))
            .ledger
        let local = try [Self.document("a")]
        for isComplete in [true, false] {
            var fetch = try Self.fetch(.record("r"))
            fetch.isComplete = isComplete
            let readable = unreadable.merge(local, with: fetch)
            #expect(try result(of: readable) == .save("r"))
            #expect(readable.ledger.unreadable.isEmpty)
        }
        for fetch in [try Self.fetch(.deleted), SyncFetch(isComplete: true)] {
            let deleted = unreadable.merge(local, with: fetch)
            #expect(try result(of: deleted) == .delete)
            #expect(deleted.ledger.unreadable.isEmpty)
        }
    }

    @Test func theWorkoutInProgressIsNeverDeletedFromICloud() throws {
        let ledger = try Self.ledger(.agreed("a"))
        let plan = ledger.merge(
            [], with: SyncFetch(isComplete: false), inProgress: fixedID(1), now: syncDate)
        #expect(plan.isEmpty)
    }

    // MARK: The same import on two devices

    static let smaller = SyncKey.workout(fixedID(1))
    static let larger = SyncKey.workout(fixedID(2))

    private func imported(_ number: Int, notes: String = "") throws -> SyncDocument {
        try workoutDocument(number, notes: notes, importID: "strong:1")
    }

    private func record(_ document: SyncDocument) -> SyncRecord {
        SyncRecord(document: document, changedAt: syncDate)
    }

    @Test(arguments: [false, true])
    func theCopyWithTheSmallerIDStaysHere(largerWasUploaded: Bool) throws {
        var ledger = try Self.ledger(.none)
        if largerWasUploaded { ledger.didStore(saved: [try imported(2)], deleted: []) }
        let mine = try imported(2)
        let plan = ledger.merge(
            [mine], with: SyncFetch(isComplete: false, records: [record(try imported(1))]))
        #expect(plan.changes.map(\.key) == [Self.smaller, Self.larger])
        #expect(plan.changes.map(\.document) == [try imported(1), nil])
        #expect(plan.deletions == (largerWasUploaded ? [Self.larger] : []))
        #expect(plan.uploads.isEmpty)
    }

    @Test func aCopyDeletedHereIsStillDeletedFromICloudAfterwards() throws {
        var ledger = try Self.ledger(.none)
        ledger.didStore(saved: [try imported(2)], deleted: [])
        let plan = try ledger.merge(
            [imported(2)], with: SyncFetch(isComplete: false, records: [record(try imported(1))]))
        ledger = plan.ledger
        ledger.didApply(plan.changes, digests: [Self.smaller: try imported(1).digest, Self.larger: nil])
        // Applied, but the deletion has not been sent.
        let again = try ledger.merge([imported(1)], with: SyncFetch(isComplete: false))
        #expect(again.deletions == [Self.larger])
    }

    @Test func theCopyWithTheSmallerIDStaysInICloud() throws {
        let plan = try Self.ledger(.none).merge(
            [imported(1)], with: SyncFetch(isComplete: false, records: [record(try imported(2))]))
        #expect(plan.changes.isEmpty)
        #expect(plan.uploads.map(\.document.key) == [Self.smaller])
        #expect(plan.deletions == [Self.larger])
        // The deletion did not arrive, so it is tried again.
        var ledger = plan.ledger
        ledger.didStore(saved: plan.uploads.map(\.document), deleted: [])
        let again = try ledger.merge([imported(1)], with: SyncFetch(isComplete: false))
        #expect(again.deletions == [Self.larger])
        #expect(again.changes.isEmpty && again.uploads.isEmpty)
    }

    @Test func twoCopiesThatArriveTogetherGiveOne() throws {
        let records = try [record(imported(1)), record(imported(2))]
        let plan = try Self.ledger(.none).merge([], with: SyncFetch(isComplete: true, records: records))
        #expect(plan.changes.map(\.key) == [Self.smaller])
        #expect(plan.deletions == [Self.larger])
    }

    @Test func aCopyThatWasDeletedDoesNotRemoveTheOther() throws {
        var ledger = try Self.ledger(.none)
        ledger.didStore(saved: [try imported(1), try imported(2)], deleted: [])
        let plan = try ledger.merge(
            [imported(2)], with: SyncFetch(isComplete: false, deleted: [Self.smaller]))
        #expect(plan.isEmpty)
    }

    // MARK: The ledger

    /// A pass can end after storing what it downloaded and before saving that it did. The stored copy is not an
    /// edit of this device, and must not beat a newer one.
    @Test(arguments: [Known.none, .agreed("a")])
    func whatWasAppliedButNotNotedIsNoEdit(known: Known) throws {
        let before = try known.title.map { [try Self.document($0)] } ?? []
        let first = try Self.ledger(known).merge(before, with: Self.fetch(.record("b")))
        #expect(try result(of: first) == .save("b"))
        // The store holds "b" now, the ledger is as saved before applying, and iCloud has moved on.
        let next = try first.ledger.merge(
            [Self.document("b")], with: Self.fetch(.record("c"), changedAt: syncDate + 1), now: syncDate + 99)
        #expect(try result(of: next) == .save("c"))
    }

    /// What was planned and then skipped is forgotten, or the same bytes made here later would pass as arrived.
    @Test func whatWasSkippedIsNotExpectedAnyMore() throws {
        var ledger = try Self.ledger(.agreed("a"))
        ledger = try ledger.merge([Self.document("a")], with: Self.fetch(.record("b"))).ledger
        // Skipped, because "c" was typed meanwhile, which wins and is sent. No answer comes back.
        ledger = try ledger.merge(
            [Self.document("c")], with: Self.fetch(.record("b"), changedAt: syncDate - 60)).ledger
        let plan = try ledger.merge([Self.document("b")], with: SyncFetch(isComplete: false))
        #expect(try result(of: plan) == .upload("b"))
    }

    @Test func anEditMadeBeforeAnApplyIsNotedKeepsItsTime() throws {
        let plan = try Self.ledger(.agreed("a"))
            .merge([Self.document("a")], with: Self.fetch(.record("b")))
        var ledger = plan.ledger
        ledger.noteEdits([try Self.document("c")], at: syncDate + 1)
        ledger.didApply(plan.changes, digests: [Self.key: try Self.document("b").digest])
        let next = try ledger.merge(
            [Self.document("c")], with: Self.fetch(.record("r"), changedAt: syncDate + 50), now: syncDate + 99)
        #expect(try result(of: next) == .save("r"))
    }

    @Test func anotherVersionsWayOfWritingDoesNotGoBackAndForth() throws {
        let mine = try Self.document("a")
        let theirs = try mine.writtenByAnotherVersion()
        #expect(theirs.digest != mine.digest)
        // Downloaded where the item is not there yet, then nothing more happens.
        let plan = try Self.ledger(.none)
            .merge([], with: SyncFetch(isComplete: false, records: [record(theirs)]))
        var ledger = plan.ledger
        ledger.didApply(plan.changes, digests: [Self.key: mine.digest])
        for fetch in [SyncFetch(isComplete: false), SyncFetch(isComplete: true, records: [record(theirs)])] {
            #expect(ledger.merge([mine], with: fetch).isEmpty)
        }
        // Where the item is there already, there is nothing to apply.
        let agreed = try Self.ledger(.agreed("a"))
            .merge([mine], with: SyncFetch(isComplete: false, records: [record(theirs)]))
        #expect(agreed.isEmpty)
        #expect(agreed.ledger.merge([mine], with: SyncFetch(isComplete: false)).isEmpty)
    }

    @Test func aNewZoneStartsTheLedgerOver() throws {
        var ledger = try Self.ledger(.agreed("a"))
        ledger.startOver(epoch: "one")
        #expect(ledger.token(appVersion: "1") == nil)
        ledger.didStore(saved: [try Self.document("a")], deleted: [])
        ledger.didRead(upTo: Data([2]), appVersion: "1")
        let same = ledger
        ledger.startOver(epoch: "one")
        #expect(ledger == same)

        ledger.startOver(epoch: "two")
        #expect(ledger.epoch == "two" && ledger.accountID == "me")
        let plan = try ledger.merge([Self.document("a")], with: SyncFetch(isComplete: true))
        #expect(try result(of: plan) == .upload("a"))
    }

    @Test func everythingIsFetchedAgainAfterAnUpdate() throws {
        let ledger = try Self.ledger(.none)
        #expect(ledger.token(appVersion: "1") == Data([1]))
        #expect(ledger.token(appVersion: "2") == nil)
    }

    @Test func theLedgerSurvivesBeingStored() throws {
        let documents = try (1...3_000).map { try workoutDocument($0) }
        var ledger = try Self.ledger(.none)
        ledger.startOver(epoch: "one")
        ledger.didRead(upTo: Data([1]), appVersion: "1")
        ledger.didStore(saved: documents, deleted: [])
        ledger = ledger.merge(
            documents.dropLast(2) + [try workoutDocument(2_999, title: "Edited"), try preferenceDocument("new")],
            with: SyncFetch(isComplete: false, unreadable: [.routine(fixedID(1))]), now: syncDate
        ).ledger
        let data = try JSONEncoder().encode(ledger)
        #expect(try JSONDecoder().decode(SyncLedger.self, from: data) == ledger)
        #expect(data.count < 3_000 * 250)
    }
}

private extension SyncMergeTests.Known {
    var title: String? {
        switch self {
        case .none: nil
        case .agreed(let title), .sent(let title): title
        }
    }
}
