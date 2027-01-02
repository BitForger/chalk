import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct PrepareForSyncTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func aCopyIsKeptBeforeTheDatesAreStamped() throws {
        let store = try TestStore()
        for n in 0..<10 { try store.addWorkout("\(n)", start: start) }
        var plates = ChalkBackup.PlateRecord()
        plates.usualBars = ["kg": 15]
        try ChalkStore.prepareForSync(store.container, safetyCopies: store.safetyCopies, plateSettings: plates)

        let copy = try #require(try store.safetyCopies.all().first)
        let backup = try ChalkBackup(data: Data(contentsOf: copy.url))
        #expect(backup.workouts.map(\.startedAt) == Array(repeating: start, count: 10))
        #expect(backup.plateSettings == plates)
        #expect(Set(try store.workouts().map(\.startedAt)).count > 1)
    }

    @Test func aNewVersionGetsACopyAndKeepsItsDates() throws {
        let store = try TestStore()
        try store.addWorkout("Old", start: start)
        try ChalkStore.prepareForSync(store.container, stampsDates: false, safetyCopies: store.safetyCopies)
        #expect(try store.safetyCopies.all().count == 1)
        #expect(try store.workouts().map(\.startedAt) == [start])
    }

    @Test func anEmptyStoreNeedsNoCopy() throws {
        let store = try TestStore()
        try ChalkStore.prepareForSync(store.container, safetyCopies: store.safetyCopies)
        #expect(try store.safetyCopies.all().isEmpty)
    }

    @Test func nothingIsStampedWithoutACopy() throws {
        let store = try TestStore()
        try store.addWorkout("Old", start: start)
        // A file where the folder should be makes writing impossible.
        try Data().write(to: store.folder)
        #expect(throws: TransferError.safetyCopyFailed) {
            try ChalkStore.prepareForSync(store.container, safetyCopies: store.safetyCopies)
        }
        #expect(try store.workouts().map(\.startedAt) == [start])
    }
}
