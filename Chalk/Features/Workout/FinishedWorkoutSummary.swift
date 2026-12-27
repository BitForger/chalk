import ChalkCore
import Foundation

/// What the user sees after finishing. A copy, so later edits or deletion cannot affect it.
struct FinishedWorkoutSummary: Identifiable {
    struct ExerciseRecord: Identifiable {
        let id: UUID
        let exerciseID: String
        let exerciseName: String
        /// At least one, the most telling first.
        let kinds: [RecordKind]
        /// The new record of the first kind, in stored units.
        let value: Double
    }

    let id: UUID
    let title: String
    let duration: TimeInterval
    let volumeKilograms: Double
    let setCount: Int
    let records: [ExerciseRecord]
    let muscles: MuscleLoadSummary
    /// Set when the finished workout is not in storage yet.
    let saveError: SaveError?

    init(_ workout: Workout, broken: [UUID: [RecordKind]], library: ExerciseLibrary, saveError: SaveError?) {
        self.saveError = saveError
        id = workout.id
        title = workout.title
        duration = workout.duration ?? 0
        volumeKilograms = workout.totalVolumeKilograms
        setCount = workout.completedSets.count
        muscles = MuscleLoadSummary(workout) { library.definition(for: $0) }
        records = workout.orderedExercises.compactMap { exercise in
            let sets = exercise.orderedSets
            let broken = Set(sets.flatMap { broken[$0.id] ?? [] })
            let kinds = RecordKind.allCases.filter(broken.contains)
            guard let first = kinds.first else { return nil }
            let value = sets.filter { $0.isCompleted && $0.kind != .warmUp }
                .compactMap { LoggedSet($0).value(for: first) }.max()
            return ExerciseRecord(
                id: exercise.id, exerciseID: exercise.exerciseID, exerciseName: library.definition(for: exercise).name,
                kinds: kinds, value: value ?? 0)
        }
    }
}

extension LoggedSet {
    nonisolated init(_ set: WorkoutSet) {
        self.init(
            weightKilograms: set.weightKilograms, reps: set.reps, durationSeconds: set.durationSeconds,
            distanceMeters: set.distanceMeters)
    }
}
