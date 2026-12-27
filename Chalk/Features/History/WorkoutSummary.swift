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
    /// The routine it was started from, which gives it its cover.
    var routineID: UUID?
    var setCount = 0
    var exercises: [Exercise] = []

    struct Exercise: Hashable, Sendable {
        let id: String
        let name: String
        let style: TrackingStyle
        /// The finished sets. Without warm-ups, unless there was nothing else.
        let sets: [SetValues]
        /// Whether one of the sets was a personal record on the day.
        var isRecord = false
    }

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
            var best: [String: [RecordKind: Double]] = [:]
            // Oldest first, so that every set is compared with what was lifted before it.
            return try workouts.reversed().map { workout in
                try Task.checkCancellation()
                var summary = WorkoutSummary(workout, definitions: definitions)
                summary.markRecords(in: workout, best: &best)
                return summary
            }
            .reversed()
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
        routineID = workout.routineID
        setCount = workout.completedSets.count
        self.exercises = zip(exercises, names).map { exercise, name in
            let done = exercise.orderedSets.filter(\.isCompleted)
            let working = done.filter { $0.kind != .warmUp }
            let sets = (working.isEmpty ? done : working).map(SetValues.init)
            return Exercise(
                id: exercise.exerciseID, name: name,
                style: SetValues.style(for: sets, preferred: definitions[exercise.exerciseID]?.tracking ?? .weightAndReps),
                sets: sets)
        }
        searchText = ([title, workout.notes] + names + exercises.map(\.exerciseName)).joined(separator: "\n")
    }
}

private extension WorkoutSummary {
    /// Agrees with `WorkoutRecords`, which looks at one workout and also says which sets they were.
    nonisolated mutating func markRecords(in workout: Workout, best: inout [String: [RecordKind: Double]]) {
        let sets = workout.orderedExercises.enumerated()
            .flatMap { index, exercise in exercise.orderedSets.map { (index: index, set: $0) } }
            .filter { $0.set.isCompleted && $0.set.kind != .warmUp }
            .sorted { $0.set.completedAt ?? .distantPast < $1.set.completedAt ?? .distantPast }
        for (index, set) in sets {
            let logged = LoggedSet(set)
            let id = exercises[index].id
            let earlier = best[id] ?? [:]
            for kind in RecordKind.allCases {
                guard let value = logged.value(for: kind), value > 0 else { continue }
                // A tiny margin ignores rounding from pound conversions, as `ExerciseRecords` does.
                if let record = earlier[kind], value > record + 0.0001 { exercises[index].isRecord = true }
                best[id, default: [:]][kind] = max(value, earlier[kind] ?? 0)
            }
        }
    }
}

extension WorkoutSummary.Exercise {
    /// Its sets in a few characters: `220 × 5 5 5`, `185–225 × 5 5 3`, `12 10 8` or `1:00 1:00`.
    @MainActor func line(weightUnit: WeightUnit, distanceUnit: DistanceUnit) -> String {
        func joined(_ values: [String]) -> String { values.joined(separator: " ") }
        switch style {
        case .weightAndReps, .bodyweightReps:
            let reps = joined(sets.map { $0.reps?.formatted() ?? "–" })
            let weights = sets.map { $0.weightKilograms ?? 0 }
            guard let low = weights.min(), let high = weights.max(), high > 0 else { return reps }
            func text(_ kilograms: Double) -> String {
                weightUnit.value(fromKilograms: kilograms).formatted(.number.precision(.fractionLength(0...2)))
            }
            let sign = style == .bodyweightReps ? "+" : ""
            return "\(sign)\(low == high ? text(low) : "\(text(low))–\(text(high))") × \(reps)"
        case .duration:
            return joined(sets.map { $0.durationSeconds?.clock ?? "–" })
        case .distanceAndDuration:
            return sets.map { $0.text(style: style, weightUnit: weightUnit, distanceUnit: distanceUnit) }
                .joined(separator: ", ")
        }
    }
}
