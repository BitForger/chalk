import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// Restoring a backup into a store that syncs.
@MainActor @Suite struct ReplaceSyncTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let id = UUID()

    /// One workout, routine, plan and custom exercise with the shared ID, dated `milliseconds` after `now`.
    private func insertItems(_ milliseconds: Double, into context: ModelContext) {
        let date = now.addingTimeInterval(milliseconds / 1000)
        insertWorkout("item", startedAt: date, endedAt: now.addingTimeInterval(600), id: id, into: context)
        let routine = Routine(name: "item")
        routine.id = id
        routine.createdAt = date
        context.insert(routine)
        let plan = TrainingPlan(name: "item")
        plan.id = id
        plan.createdAt = date
        context.insert(plan)
        let custom = CustomExercise(name: "item")
        custom.exerciseID = "custom.\(id)"
        custom.createdAt = date
        context.insert(custom)
    }

    private func store(_ milliseconds: Double? = nil) throws -> TestStore {
        let store = try TestStore()
        if let milliseconds {
            try elsewhere(store.container) { insertItems(milliseconds, into: $0) }
        }
        return store
    }

    /// The workout, routine, plan and custom exercise dates.
    private func dates(_ store: TestStore) throws -> [[Date]] {
        let context = ModelContext(store.container)
        return [
            try context.all(Workout.self).map(\.startedAt), try context.all(Routine.self).map(\.createdAt),
            try context.all(TrainingPlan.self).map(\.createdAt),
            try context.all(CustomExercise.self).map(\.createdAt),
        ]
    }

    private func second(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate.rounded(.down) }

    @Test(arguments: [false, true])
    func aReplacedItemKeepsItsStoredDate(stamps: Bool) async throws {
        let backup = try await store(900).transfer.backup()
        let stored = try store(300)
        let before = try dates(stored)
        _ = try await stored.transfer.restore(backup, mode: .replace, stampsDates: stamps)
        #expect(try dates(stored) == before)
    }

    /// The other device has the old records, receives the new ones, tidies, and only then hears of the deletion.
    @Test(arguments: [false, true])
    func aReplaceArrivingBeforeItsDeletionsLosesNothing(stamps: Bool) async throws {
        // Made before the dates of the store were stamped.
        let backup = try await store(900).transfer.backup()
        let here = try store(300)
        _ = try await here.transfer.restore(backup, mode: .replace, stampsDates: stamps)
        let replacement = try await here.transfer.backup()

        let there = try store(300)
        let context = there.container.mainContext
        let session = try WorkoutSessionStore(context: context)
        let old: [any PersistentModel] = try context.all(Workout.self) + context.all(Routine.self)
            + context.all(TrainingPlan.self) + context.all(CustomExercise.self)
        let oldIDs = Set(old.map(\.persistentModelID))
        func deleteOld<Model: PersistentModel>(_ type: Model.Type, in context: ModelContext) throws {
            try context.all(type).filter { oldIDs.contains($0.persistentModelID) }.forEach(context.delete)
        }
        try elsewhere(there.container) { context in
            replacement.workouts.forEach { $0.insert(into: context) }
            replacement.routines.forEach { $0.insert(into: context) }
            replacement.plans.forEach { $0.insert(into: context) }
            replacement.customExercises.forEach { $0.insert(into: context) }
        }
        try session.tidy(now: now)
        try elsewhere(there.container) { context in
            try deleteOld(Workout.self, in: context)
            try deleteOld(Routine.self, in: context)
            try deleteOld(TrainingPlan.self, in: context)
            try deleteOld(CustomExercise.self, in: context)
        }
        try session.tidy(now: now)
        #expect(try dates(there).map(\.count) == [1, 1, 1, 1])
    }

    @Test(arguments: [RestoreMode.merge, .replace])
    func itemsNewToAStampedStoreGetADateOfTheirOwn(mode: RestoreMode) async throws {
        let source = try TestStore()
        try elsewhere(source.container) { context in
            // Different IDs, so that each is stamped by itself.
            for n in 0..<10 {
                insertWorkout("\(n)", startedAt: now, endedAt: now.addingTimeInterval(600), into: context)
                let routine = Routine(name: "\(n)")
                routine.createdAt = now
                context.insert(routine)
            }
        }
        let backup = try await source.transfer.backup()

        let stamped = try store()
        _ = try await stamped.transfer.restore(backup, mode: mode, stampsDates: true)
        for dates in try dates(stamped).prefix(2) {
            #expect(dates.allSatisfy { second($0) == second(now) })
            #expect(Set(dates).count > 1)
        }

        let unstamped = try store()
        _ = try await unstamped.transfer.restore(backup, mode: mode)
        #expect(try dates(unstamped).flatMap(\.self).allSatisfy { $0 == now })
    }

    /// Nothing ticked off, so `tidy` never ends it.
    private func unfinished(startedAt: Date) throws -> TestStore {
        let store = try TestStore()
        try elsewhere(store.container) {
            insertWorkout("unfinished", startedAt: startedAt, id: id, ticked: 0, into: $0)
        }
        return store
    }

    private var empty: ChalkBackup {
        ChalkBackup(createdAt: now, workouts: [], routines: [], customExercises: [], exercisePreferences: [])
    }

    @Test(arguments: [1.0, 1_000_000])
    func thisDevicesWorkoutStopsAReplaceHoweverOld(age: Double) async throws {
        let store = try unfinished(startedAt: now.addingTimeInterval(-age))
        await #expect(throws: TransferError.workoutInProgress) {
            try await store.transfer.restore(empty, mode: .replace, ownWorkoutID: id, now: now)
        }
        #expect(try store.count(Workout.self) == 1)
    }

    @Test func anotherDevicesStopsItForADayAndIsNamedAsSuch() async throws {
        let store = try unfinished(startedAt: now.addingTimeInterval(-86_399))
        await #expect(throws: TransferError.workoutOnAnotherDevice) {
            try await store.transfer.restore(empty, mode: .replace, ownWorkoutID: UUID(), now: now)
        }
        #expect(try store.count(Workout.self) == 1)
    }

    @Test func anotherDevicesNoLongerStopsItAfterADay() async throws {
        let store = try unfinished(startedAt: now.addingTimeInterval(-86_401))
        _ = try await store.transfer.restore(empty, mode: .replace, ownWorkoutID: UUID(), now: now)
        #expect(try store.count(Workout.self) == 0)
    }

    /// With one here and one elsewhere, the one on screen is what the user can act on.
    @Test func thisDevicesWorkoutIsNamedBeforeAnothers() async throws {
        let store = try unfinished(startedAt: now.addingTimeInterval(-100))
        try elsewhere(store.container) {
            insertWorkout("elsewhere", startedAt: now.addingTimeInterval(-50), ticked: 0, into: $0)
        }
        await #expect(throws: TransferError.workoutInProgress) {
            try await store.transfer.restore(empty, mode: .replace, ownWorkoutID: id, now: now)
        }
    }
}
