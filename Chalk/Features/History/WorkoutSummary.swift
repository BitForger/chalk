import ChalkCore
import Foundation
import SwiftData

/// Everything the history list shows or searches for one workout. A plain value, so scrolling and
/// searching never touch the database.
nonisolated struct WorkoutSummary: Identifiable, Hashable, Sendable {
    let id: PersistentIdentifier
    let title: String
    let startedAt: Date
    let duration: TimeInterval
    let volumeKilograms: Double
    let exerciseNames: [String]
    let searchText: String

    func matches(_ words: [Substring]) -> Bool {
        words.allSatisfy { searchText.localizedStandardContains($0) }
    }

    /// Every finished workout, newest first. Reads with its own context, away from the main thread,
    /// because walking a thousand workouts takes long enough to drop frames.
    @concurrent
    static func loadAll(from container: ModelContainer, exercises: [ExerciseDefinition]) async throws -> [WorkoutSummary] {
        let definitions = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let context = ModelContext(container)
        // Held until the end so that the relationships below are already in memory.
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        var entries = FetchDescriptor<WorkoutExercise>()
        entries.relationshipKeyPathsForPrefetching = [\.sets]
        let loadedEntries = try context.fetch(entries)
        let workouts = try context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))
        return try withExtendedLifetime((sets, loadedEntries)) {
            try workouts.map { workout in
                try Task.checkCancellation()
                return WorkoutSummary(workout, definitions: definitions)
            }
        }
    }
}

extension WorkoutSummary {
    nonisolated init(_ workout: Workout, definitions: [String: ExerciseDefinition]) {
        let exercises = workout.orderedExercises
        let names = exercises.map { definitions[$0.exerciseID]?.name ?? $0.exerciseName }
        id = workout.persistentModelID
        title = WorkoutTitle.text(
            title: workout.title, startedAt: workout.startedAt,
            primaryMuscles: exercises.flatMap { definitions[$0.exerciseID]?.primaryMuscles ?? [] })
        startedAt = workout.startedAt
        duration = workout.duration ?? 0
        volumeKilograms = workout.totalVolumeKilograms
        exerciseNames = names
        searchText = ([title, workout.notes] + names + exercises.map(\.exerciseName)).joined(separator: "\n")
    }
}
