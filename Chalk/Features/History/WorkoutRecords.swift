import ChalkCore
import Foundation
import SwiftData

/// Finds the sets of a workout that were personal records on the day.
enum WorkoutRecords {
    /// Records per set ID. Each set is compared with everything logged before it, earlier sets of the
    /// same workout included.
    static func find(in workout: Workout, container: ModelContainer) async throws -> [UUID: [RecordKind]] {
        let ids = Set(workout.orderedExercises.map(\.exerciseID))
        let earlier = try await earlierSets(of: ids, before: workout.startedAt, in: container)
        try Task.checkCancellation()

        // It can have been deleted while the history was being read.
        guard !workout.wasDeleted else { return [:] }

        var best = earlier.mapValues { ExerciseRecords(sets: $0.map(\.completedSet)) }
        var result: [UUID: [RecordKind]] = [:]
        // `sorted` is stable, so sets without distinct times keep their place in the workout.
        for set in workout.completedSets.sorted(by: { $0.completedAt! < $1.completedAt! }) {
            guard let id = set.exercise?.exerciseID else { continue }
            let broken = best[id, default: ExerciseRecords()].broken(by: set)
            if !broken.isEmpty { result[set.id] = broken }
            best[id, default: ExerciseRecords()].include(set)
        }
        return result
    }

    /// The distinct sets logged before `date`. Read off the main thread, since a lift done weekly for
    /// years has thousands; as distinct values only a few hundred are left.
    @concurrent
    private nonisolated static func earlierSets(
        of exerciseIDs: Set<String>, before date: Date, in container: ModelContainer
    ) async throws -> [String: Set<SetValues>] {
        let context = ModelContext(container)
        var result: [String: Set<SetValues>] = [:]
        for id in exerciseIDs {
            try Task.checkCancellation()
            // The date is compared in Swift: iOS 18 crashes on predicates that reach through two optional
            // relationships.
            var descriptor = FetchDescriptor<WorkoutExercise>(predicate: #Predicate { $0.exerciseID == id })
            descriptor.relationshipKeyPathsForPrefetching = [\.sets, \.workout]
            for entry in try context.fetch(descriptor) {
                guard let workout = entry.workout, !workout.isActive, workout.startedAt < date else { continue }
                for set in entry.sets ?? [] where set.isCompleted && set.kind != .warmUp {
                    result[id, default: []].insert(SetValues(set))
                }
            }
        }
        return result
    }
}

private extension SetValues {
    /// A set that is never stored, so that `ExerciseRecords` stays the only place that knows what a record is.
    var completedSet: WorkoutSet {
        WorkoutSet(
            weightKilograms: weightKilograms, reps: reps, durationSeconds: durationSeconds,
            distanceMeters: distanceMeters, completedAt: .distantPast)
    }
}
