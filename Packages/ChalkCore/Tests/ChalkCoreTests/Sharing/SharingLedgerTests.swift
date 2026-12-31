import Foundation
import Testing
@testable import ChalkCore

@Suite struct SharingLedgerTests {
    private func copy(_ title: String, id: UUID = UUID()) throws -> SharedCopy {
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        return try SharedCopy(SharedWorkout(id: id, title: title, startedAt: date, endedAt: date, exercises: []))
    }

    private func ledger(holding copies: [SharedCopy]) -> SharingLedger {
        var ledger = SharingLedger(accountID: "me")
        ledger.didStore(saved: copies, deleted: [])
        return ledger
    }

    @Test func sendsOnlyTheDifference() throws {
        let (kept, old, removed, new) = try (copy("Kept"), copy("Old"), copy("Removed"), copy("New"))
        let edited = try copy("Edited", id: old.id)
        var ledger = ledger(holding: [kept, old, removed])

        let changes = ledger.changes(to: [new, edited, kept])
        #expect(changes.saves == [new, edited])
        #expect(changes.deletions == [removed.id])
        #expect(!changes.isEmpty)

        ledger.didStore(saved: changes.saves, deleted: changes.deletions)
        #expect(ledger.changes(to: [new, edited, kept]).isEmpty)
        #expect(ledger.changes(to: []).deletions == [new.id, edited.id, kept.id].sorted())
    }

    @Test func aDeletionAloneIsAChange() throws {
        let removed = try copy("Removed")
        let changes = ledger(holding: [removed]).changes(to: [])
        #expect(changes.saves.isEmpty)
        #expect(changes.deletions == [removed.id])
        #expect(!changes.isEmpty)
    }

    /// The iPhone and the iPad share into the same place, and each may hold workouts the other does not.
    @Test func neverDeletesWhatAnotherDeviceUploaded() throws {
        let (phone, pad) = try (copy("Phone"), copy("Pad"))
        #expect(ledger(holding: [phone]).changes(to: [phone]).isEmpty)
        #expect(ledger(holding: [phone]).changes(to: []).deletions == [phone.id])
        #expect(ledger(holding: [pad]).changes(to: []).deletions == [pad.id])
        #expect(SharingLedger(accountID: "me").changes(to: []).isEmpty)
    }

    @Test func anInterruptedUploadCarriesOn() throws {
        let copies = try (0..<5).map { try copy("\($0)") }
        let removed = try [copy("Removed 1"), copy("Removed 2")]
        var ledger = ledger(holding: removed)

        ledger.didStore(saved: Array(copies[0..<2]), deleted: [removed[0].id])
        let rest = ledger.changes(to: copies)
        #expect(rest.saves == Array(copies[2...]))
        #expect(rest.deletions == [removed[1].id])

        // Being told twice changes nothing.
        let once = ledger
        ledger.didStore(saved: Array(copies[0..<2]), deleted: [removed[0].id])
        #expect(ledger == once)
    }

    /// The answer to an upload can get lost after iCloud has stored it.
    @Test func whatWasSentButNotConfirmedIsSentAgainOrDeleted() throws {
        let new = try copy("New")
        var ledger = SharingLedger(accountID: "me")
        ledger.willSend(ledger.changes(to: [new]))
        #expect(ledger.changes(to: [new]).saves == [new])
        #expect(ledger.changes(to: []).deletions == [new.id])

        ledger.didStore(saved: [new], deleted: [])
        #expect(ledger.changes(to: [new]).isEmpty)
    }

    /// iCloud may hold either version, so neither counts as uploaded.
    @Test func anEditThatIsUndoneBeforeItWasConfirmedIsSent() throws {
        let old = try copy("Old")
        var ledger = ledger(holding: [old])
        ledger.willSend(ledger.changes(to: [try copy("Edited", id: old.id)]))
        #expect(ledger.changes(to: [old]).saves == [old])
    }

    @Test func aWorkoutRestoredBeforeItsDeletionWasConfirmedIsSent() throws {
        let workout = try copy("Restored")
        var ledger = ledger(holding: [workout])
        ledger.willSend(ledger.changes(to: []))
        #expect(ledger.changes(to: []).deletions == [workout.id])
        #expect(ledger.changes(to: [workout]).saves == [workout])
    }

    @Test func survivesBeingStored() throws {
        let copies = try [copy("A"), copy("B")]
        var ledger = ledger(holding: copies)
        ledger.willSend(ledger.changes(to: copies + [try copy("C")]))
        let read = try JSONDecoder().decode(SharingLedger.self, from: JSONEncoder().encode(ledger))
        #expect(read == ledger)
        #expect(read.accountID == "me")
        #expect(read.changes(to: copies).saves.isEmpty && read.changes(to: copies).deletions.count == 1)
    }
}
