import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// Adjustments and reviews in backups.
@MainActor @Suite struct AdjustmentBackupTests {
    static let version2 = """
    {"avoidedExercises":[{"createdAt":600000000,"exerciseID":"Plank"}],"createdAt":700000000,"customExercises":[],
    "exercisePreferences":[],"format":"dev.bitforger.chalk.backup","plans":[{"createdAt":600000000,
    "id":"00000000-0000-0000-0000-000000000007","name":"Mine","routineIDStrings":[],
    "sharedID":"00000000-0000-0000-0000-000000000007","sortIndex":0}],"routines":[],"steadinessAnswers":[],
    "version":2,"workouts":[]}
    """

    @Test func version2FilesStillOpen() async throws {
        let backup = try ChalkBackup(data: Data(Self.version2.utf8))
        #expect(backup.plans.map(\.reviewedAt) == [nil])
        #expect(backup.exercisePreferences.map(\.isAvoided) == [true])
        let store = try TestStore()
        _ = try await store.transfer.restore(backup, mode: .replace)
        #expect(try await store.transfer.backup().plans == backup.plans)
    }

    @Test func anActiveAdjustmentSurvivesABackupAndCanStillBeUndone() async throws {
        let fixture = try AdjustFixture()
        let workout = try fixture.store.start(fixture.routine())
        let original = Shape(workout)
        try fixture.store.adjust(isLighter: true, minutes: 15)
        let data = try await TransferStore(container: fixture.container).backupData()

        let other = try TestStore()
        _ = try await other.transfer.restore(try ChalkBackup(data: data), mode: .replace)
        let restored = try AdjustFixture(container: other.container)
        try restored.store.adjust(isLighter: false, minutes: nil)
        #expect(Shape(try #require(restored.store.active)) == original)
    }

    @Test func mergeDoesNotBringBackAnUndoneAdjustment() async throws {
        let store = try TestStore()
        let fixture = try AdjustFixture(container: store.container)
        _ = try fixture.store.start(fixture.routine())
        try fixture.store.adjust(isLighter: true, minutes: nil)
        let plan = try #require(try fixture.plans.all().first)
        try fixture.plans.markReviewed(plan, at: Date(timeIntervalSinceReferenceDate: 10))
        let backup = try await store.transfer.backup()
        try fixture.store.adjust(isLighter: false, minutes: nil)
        try fixture.plans.markReviewed(plan, at: Date(timeIntervalSinceReferenceDate: 20))
        _ = try await store.transfer.restore(backup, mode: .merge)
        let now = try await store.transfer.backup()
        #expect(now.workouts.map(\.isLighter) == [false])
        #expect(now.plans.map(\.reviewedAt) == [Date(timeIntervalSinceReferenceDate: 20)])

        // Into a store without the workout, it comes along.
        let empty = try TestStore()
        _ = try await empty.transfer.restore(backup, mode: .merge)
        let merged = try await empty.transfer.backup()
        #expect(merged.workouts == backup.workouts && merged.workouts.map(\.isLighter) == [true])
    }
}
