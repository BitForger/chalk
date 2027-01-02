import Foundation
import SwiftData

/// Shared lookups over finished workouts.
@MainActor
public struct WorkoutHistory {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    /// Finished workouts, newest first.
    public func finished(limit: Int? = nil) throws -> [Workout] {
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return try context.fetch(descriptor)
    }

    /// Every finished appearance of an exercise, newest first.
    public func entries(for exerciseID: String, before date: Date = .distantFuture) throws -> [WorkoutExercise] {
        let descriptor = FetchDescriptor<WorkoutExercise>(predicate: #Predicate { $0.exerciseID == exerciseID })
        return try context.fetch(descriptor)
            .filter { entry in
                guard let workout = entry.workout else { return false }
                return !workout.isActive && workout.startedAt < date
            }
            .sorted { ($0.workout?.startedAt ?? .distantPast) > ($1.workout?.startedAt ?? .distantPast) }
    }

    /// Completed sets from the last time an exercise was done, in order.
    public func previousSets(for exerciseID: String, before date: Date = .distantFuture) throws -> [WorkoutSet] {
        for entry in try entries(for: exerciseID, before: date) {
            let sets = entry.orderedSets.filter(\.isCompleted)
            if !sets.isEmpty { return sets }
        }
        return []
    }

    public func records(for exerciseID: String, before date: Date = .distantFuture) throws -> ExerciseRecords {
        ExerciseRecords(sets: try entries(for: exerciseID, before: date).flatMap(\.orderedSets))
    }
}
