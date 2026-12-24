import Foundation
import SwiftData

/// Reads finished workouts in the background, with a context of its own.
/// It sees everything that has been saved, and nothing that has not.
public struct StatisticsReader: Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    /// Every finished workout, oldest first.
    @concurrent
    public func workouts() async throws -> [LoggedWorkout] {
        let context = ModelContext(container)
        let workouts = try context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt)]
        ))
        try Task.checkCancellation()
        let exercises = try context.fetch(FetchDescriptor<WorkoutExercise>(sortBy: [SortDescriptor(\.sortIndex)]))
        try Task.checkCancellation()
        // Fetching each table once is far quicker than following the relationships of every workout.
        let warmUp = SetKind.warmUp.rawValue
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.completedAt != nil && $0.kindRaw != warmUp },
            sortBy: [SortDescriptor(\.sortIndex)]
        ))
        try Task.checkCancellation()

        var setsByExercise: [PersistentIdentifier: [LoggedSet]] = [:]
        for set in sets {
            guard let exercise = set.exercise else { continue }
            setsByExercise[exercise.persistentModelID, default: []].append(LoggedSet(set))
        }
        var exercisesByWorkout: [PersistentIdentifier: [LoggedExercise]] = [:]
        for exercise in exercises {
            guard let workout = exercise.workout, let sets = setsByExercise[exercise.persistentModelID]
            else { continue }
            exercisesByWorkout[workout.persistentModelID, default: []].append(
                LoggedExercise(exerciseID: exercise.exerciseID, name: exercise.exerciseName, sets: sets))
        }
        return workouts.map { workout in
            LoggedWorkout(
                id: workout.id, title: workout.title, startedAt: workout.startedAt,
                duration: workout.duration ?? 0, exercises: exercisesByWorkout[workout.persistentModelID] ?? [])
        }
    }

    /// Everything logged for one exercise.
    @concurrent
    public func history(for exerciseID: String) async throws -> ExerciseHistory {
        let context = ModelContext(container)
        let entries = try context.fetch(FetchDescriptor<WorkoutExercise>(
            predicate: #Predicate { $0.exerciseID == exerciseID }, sortBy: [SortDescriptor(\.sortIndex)]
        ))
        var workouts: [UUID: LoggedWorkout] = [:]
        for entry in entries {
            try Task.checkCancellation()
            guard let workout = entry.workout, !workout.isActive else { continue }
            let sets = entry.orderedSets.filter { $0.isCompleted && $0.kind != .warmUp }.map(LoggedSet.init)
            workouts[workout.id, default: LoggedWorkout(id: workout.id, startedAt: workout.startedAt)]
                .exercises.append(LoggedExercise(exerciseID: exerciseID, name: entry.exerciseName, sets: sets))
        }
        return ExerciseHistory(exerciseID: exerciseID, workouts: Array(workouts.values))
    }
}

extension LoggedSet {
    init(_ set: WorkoutSet) {
        self.init(
            weightKilograms: set.weightKilograms, reps: set.reps,
            durationSeconds: set.durationSeconds, distanceMeters: set.distanceMeters)
    }
}
