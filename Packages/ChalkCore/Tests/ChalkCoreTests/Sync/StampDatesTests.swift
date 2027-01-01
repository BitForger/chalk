import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// Copies of one item are told apart by their dates, which are the same on two devices filled from one backup.
@MainActor @Suite struct StampDatesTests {
    /// Gives the same numbers for the same seed.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// Gives one number over and over. Which item is stamped first is not fixed, so only this gives every item a
    /// millisecond that a test can rely on.
    struct Constant: RandomNumberGenerator {
        var value: UInt64
        mutating func next() -> UInt64 { value }
    }

    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// The same items on every device, as if restored from one backup.
    private func filled() throws -> ModelContainer {
        let container = try ChalkStore.inMemory()
        try elsewhere(container) { context in
            for n in 0..<20 {
                let date = start.addingTimeInterval(Double(n) * 100)
                insertWorkout("\(n)", startedAt: date, endedAt: date.addingTimeInterval(600), into: context)
                let routine = Routine(name: "\(n)")
                routine.createdAt = date.addingTimeInterval(0.9999)
                context.insert(routine)
                let plan = TrainingPlan(name: "\(n)")
                plan.createdAt = date
                context.insert(plan)
                let custom = CustomExercise(name: "\(n)")
                custom.createdAt = date
                context.insert(custom)
            }
            insertWorkout("unfinished", startedAt: start.addingTimeInterval(5000), ticked: 0, into: context)
        }
        return container
    }

    private func dates(_ container: ModelContainer) throws -> [Date] {
        let context = ModelContext(container)
        return try context.all(Workout.self).sorted { $0.title < $1.title }.map(\.startedAt)
            + context.all(Routine.self).sorted { $0.name < $1.name }.map(\.createdAt)
            + context.all(TrainingPlan.self).sorted { $0.name < $1.name }.map(\.createdAt)
            + context.all(CustomExercise.self).sorted { $0.name < $1.name }.map(\.createdAt)
    }

    private func second(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate.rounded(.down) }

    @Test func everyDateMovesWithinItsSecondAndCopiesCanThenBeToldApart() throws {
        let (one, two) = (try filled(), try filled())
        let before = try dates(one)
        var first = Seeded(state: 1), other = Seeded(state: 2)
        try ChalkStore.stampDates(in: one, using: &first)
        try ChalkStore.stampDates(in: two, using: &other)
        let (after, elsewhere) = (try dates(one), try dates(two))
        #expect(after.count == 81)
        #expect(after.map(second) == before.map(second))
        #expect(elsewhere.map(second) == before.map(second))
        // Apart even after iCloud has cut them to the millisecond. A pair can tie by chance, about 1 in 1000.
        #expect(zip(after, elsewhere).count { $0.syncMilliseconds != $1.syncMilliseconds } >= 75)
        // What iCloud hands back compares the same as what stayed here.
        #expect(after.allSatisfy { date in
            let cut = Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded(.down) / 1000)
            return cut.syncMilliseconds == date.syncMilliseconds
        })
    }

    /// The first set is ticked off 2.5 ms after the start, and the other workout ends where it starts.
    @Test func aStartNeverPassesTheFirstSetOrTheEnd() throws {
        for seed in 0..<40 {
            let container = try ChalkStore.inMemory()
            try elsewhere(container) { context in
                let quick = insertWorkout("quick", startedAt: start, endedAt: start.addingTimeInterval(60), into: context)
                quick.orderedExercises[0].orderedSets[0].completedAt = start.addingTimeInterval(0.0025)
                context.insert(Workout(title: "empty", startedAt: start, endedAt: start))
            }
            var generator = Seeded(state: UInt64(seed))
            try ChalkStore.stampDates(in: container, using: &generator)
            for workout in try ModelContext(container).all(Workout.self) {
                #expect(second(workout.startedAt) == second(start))
                #expect(workout.startedAt <= workout.endedAt!)
                #expect(workout.completedSets.allSatisfy { workout.startedAt <= $0.completedAt! })
            }
        }
    }

    private func insert(_ backup: ChalkBackup, into container: ModelContainer) throws {
        try elsewhere(container) { context in
            backup.workouts.forEach { $0.insert(into: context) }
            backup.routines.forEach { $0.insert(into: context) }
            backup.plans.forEach { $0.insert(into: context) }
            backup.customExercises.forEach { $0.insert(into: context) }
        }
    }

    private func rows(_ container: ModelContainer) throws -> ChalkBackup {
        try ChalkBackup(context: ModelContext(container), createdAt: start)
    }

    /// Two devices restore one backup, stamp, receive each other's rows and tidy, neither knowing of the other.
    @Test func twoDevicesFilledFromOneBackupEndWithTheSameSingleItems() throws {
        let backup = try rows(try filled())
        let (one, two) = (try ChalkStore.inMemory(), try ChalkStore.inMemory())
        try insert(backup, into: one)
        try insert(backup, into: two)
        var first = Constant(value: .max / 4), other = Constant(value: .max / 4 * 3)
        try ChalkStore.stampDates(in: one, using: &first)
        try ChalkStore.stampDates(in: two, using: &other)
        let (fromOne, fromTwo) = (try rows(one), try rows(two))
        try insert(fromTwo, into: one)
        try insert(fromOne, into: two)
        for container in [one, two] {
            try WorkoutSessionStore(context: container.mainContext).tidy(now: start.addingTimeInterval(5001))
        }

        // Sorted, because the two unfinished copies share a title.
        #expect(try dates(one).sorted() == dates(two).sorted())
        let kept = try rows(one)
        // Both copies of the unfinished workout are left alone.
        #expect(kept.workouts.count == 22)
        #expect(Set(kept.workouts.map(\.id)) == Set(backup.workouts.map(\.id)))
        #expect(kept.routines.count == 20)
        #expect(kept.plans.count == 20)
        #expect(kept.customExercises.count == 20)
        #expect(kept.workouts.flatMap(\.exercises).flatMap(\.sets).count == 44)
    }
}
