import Foundation
import SwiftData

/// The dates that tell copies of one item apart, as a store has them.
struct StoredDates {
    private(set) var workouts: [UUID: [Date]] = [:]
    private(set) var routines: [UUID: Date] = [:]
    private(set) var plans: [UUID: Date] = [:]
    private(set) var exercises: [String: Date] = [:]

    init() {}

    init(_ context: ModelContext) throws {
        workouts = Dictionary(grouping: try context.fetch(FetchDescriptor<Workout>()), by: \.id)
            .mapValues { $0.map(\.startedAt) }
        routines = Dictionary(
            try context.fetch(FetchDescriptor<Routine>()).map { ($0.id, $0.createdAt) }, uniquingKeysWith: min)
        plans = Dictionary(
            try context.fetch(FetchDescriptor<TrainingPlan>()).map { ($0.id, $0.createdAt) }, uniquingKeysWith: min)
        exercises = Dictionary(
            try context.fetch(FetchDescriptor<CustomExercise>()).map { ($0.exerciseID, $0.createdAt) },
            uniquingKeysWith: min)
    }
}

extension ChalkBackup {
    /// An item that replaces a stored one keeps its date. Sync can bring the new record to another device before the
    /// deletion of the old one, and with unequal dates `tidy` there would delete the new one: then both are gone.
    ///
    /// With `stamping`, every other item gets a date of its own, as `ChalkStore.stampDates` gave those of the store.
    mutating func settleDates(keeping stored: StoredDates, stamping: Bool) {
        var generator = SystemRandomNumberGenerator()
        func date(_ date: Date, keeping kept: Date?, notAfter limit: Date? = nil) -> Date {
            if let kept { return kept }
            return stamping ? ChalkStore.stamped(date, notAfter: limit, using: &generator) : date
        }
        func second(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate.rounded(.down) }

        for index in workouts.indices {
            let workout = workouts[index]
            // `tidy` only compares workouts that start in the same second.
            let kept = stored.workouts[workout.id]?.filter { second($0) == second(workout.startedAt) }.min()
            let firstCompleted = workout.exercises.flatMap(\.sets).compactMap(\.completedAt).min()
            workouts[index].startedAt = date(
                workout.startedAt, keeping: kept, notAfter: [workout.endedAt, firstCompleted].compactMap(\.self).min())
        }
        for index in routines.indices {
            routines[index].createdAt = date(routines[index].createdAt, keeping: stored.routines[routines[index].id])
        }
        for index in plans.indices {
            plans[index].createdAt = date(plans[index].createdAt, keeping: stored.plans[plans[index].id])
        }
        for index in customExercises.indices {
            customExercises[index].createdAt = date(
                customExercises[index].createdAt, keeping: stored.exercises[customExercises[index].exerciseID])
        }
    }
}
