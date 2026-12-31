import Foundation

extension SharedWorkout {
    /// `nil` for a workout that is still in progress or has no completed set.
    /// `definition` is the built-in or custom exercise, or `nil` if it no longer exists.
    public init?(_ workout: Workout, definition: (String) -> ExerciseDefinition?) {
        guard let endedAt = workout.endedAt else { return nil }
        // Sync or an import can leave two children with the same index. Without the ID their order would change
        // from one read to the next, and the workout would be uploaded again each time.
        let exercises = workout.orderedExercises
            .sorted { ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id) }
            .compactMap { Exercise($0, definition: definition($0.exerciseID)) }
        guard !exercises.isEmpty else { return nil }
        self.init(
            id: workout.id, title: workout.title, startedAt: workout.startedAt, endedAt: endedAt, exercises: exercises)
    }
}

private extension SharedWorkout.Exercise {
    init?(_ exercise: WorkoutExercise, definition: ExerciseDefinition?) {
        let sets = exercise.orderedSets.filter(\.isCompleted)
            .sorted { ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id) }
            .map(SharedWorkout.Set.init)
        guard !sets.isEmpty else { return nil }
        self.init(
            exerciseID: exercise.exerciseID, name: definition?.name ?? exercise.exerciseName,
            trackingRaw: (definition?.tracking ?? TrackingStyle(likelyFor: sets)).rawValue,
            primaryMusclesRaw: definition?.primaryMuscles.map(\.rawValue) ?? [],
            supersetID: exercise.supersetID, sets: sets)
    }
}

private extension SharedWorkout.Set {
    init(_ set: WorkoutSet) {
        self.init(
            kindRaw: set.kindRaw, weightKilograms: set.weightKilograms, reps: set.reps,
            durationSeconds: set.durationSeconds, distanceMeters: set.distanceMeters)
    }
}
