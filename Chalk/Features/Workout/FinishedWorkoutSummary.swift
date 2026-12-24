import ChalkCore
import Foundation

/// What the user sees after finishing. A copy, so later edits or deletion cannot affect it.
struct FinishedWorkoutSummary: Identifiable {
    struct ExerciseRecord: Identifiable {
        let id: UUID
        let exerciseName: String
        let kinds: [RecordKind]
    }

    let id: UUID
    let title: String
    let duration: TimeInterval
    let volumeKilograms: Double
    let setCount: Int
    let records: [ExerciseRecord]
    /// Set when the finished workout is not in storage yet.
    let saveError: SaveError?

    init(_ workout: Workout, broken: [UUID: [RecordKind]], library: ExerciseLibrary, saveError: SaveError?) {
        self.saveError = saveError
        id = workout.id
        title = workout.title
        duration = workout.duration ?? 0
        volumeKilograms = workout.totalVolumeKilograms
        setCount = workout.completedSets.count
        records = workout.orderedExercises.compactMap { exercise in
            let kinds = Set(exercise.orderedSets.flatMap { broken[$0.id] ?? [] })
            guard !kinds.isEmpty else { return nil }
            return ExerciseRecord(
                id: exercise.id, exerciseName: library.definition(for: exercise).name,
                kinds: RecordKind.allCases.filter(kinds.contains))
        }
    }
}
