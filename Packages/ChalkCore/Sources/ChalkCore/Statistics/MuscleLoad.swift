import Foundation

/// How much one muscle is trained, in sets. A main muscle gets a whole set and a secondary one half of it.
public struct MuscleLoad: Identifiable, Hashable, Sendable {
    public let muscle: Muscle
    /// Every set except warm-ups, ticked off or not.
    public let planned: Double
    /// The part of `planned` that is ticked off.
    public let done: Double
    public var id: Muscle { muscle }

    /// How strongly to shade a muscle.
    public enum Level: Int, CaseIterable, Comparable, Sendable {
        case none, light, moderate, high, veryHigh

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var level: Level { Self.level(forSets: planned) }

    /// Also for shading by `done`.
    public static func level(forSets sets: Double) -> Level {
        if sets >= 9 { .veryHigh } else if sets >= 6 { .high } else if sets >= 3 { .moderate }
        else if sets > 0 { .light } else { .none }
    }
}

/// The muscles trained by one workout or routine.
public struct MuscleLoadSummary: Hashable, Sendable {
    /// Only muscles with planned sets, most first.
    public let loads: [MuscleLoad]
    /// Exercises with sets to count that are missing from `loads`, because they are unknown or list no muscles.
    public let skippedExercises: Int
    /// Every set except warm-ups, counted once each, whatever muscles it trains.
    public let plannedSets: Int
    /// The part of `plannedSets` that is ticked off.
    public let doneSets: Int

    public init(
        exercises: some Sequence<(definition: ExerciseDefinition?, sets: [(kind: SetKind, isCompleted: Bool)])>
    ) {
        var totals: [Muscle: (planned: Double, done: Double)] = [:]
        var skipped = 0
        var allPlanned = 0
        var allDone = 0
        for (definition, sets) in exercises {
            let counted = sets.filter { $0.kind != .warmUp }
            guard !counted.isEmpty else { continue }
            let done = counted.count(where: \.isCompleted)
            allPlanned += counted.count
            allDone += done
            var shares: [Muscle: Double] = [:]
            for muscle in definition?.secondaryMuscles ?? [] { shares[muscle] = 0.5 }
            // Written second, so a muscle in both lists counts as a main one.
            for muscle in definition?.primaryMuscles ?? [] { shares[muscle] = 1 }
            guard !shares.isEmpty else {
                skipped += 1
                continue
            }
            for (muscle, share) in shares {
                totals[muscle, default: (0, 0)].planned += share * Double(counted.count)
                totals[muscle, default: (0, 0)].done += share * Double(done)
            }
        }
        loads = totals
            .map { MuscleLoad(muscle: $0.key, planned: $0.value.planned, done: $0.value.done) }
            .sorted { ($1.planned, $0.muscle.rawValue) < ($0.planned, $1.muscle.rawValue) }
        skippedExercises = skipped
        plannedSets = allPlanned
        doneSets = allDone
    }

    /// A live or finished workout. A deleted one gives an empty summary.
    @MainActor
    public init(_ workout: Workout, definition: (WorkoutExercise) -> ExerciseDefinition) {
        self.init(exercises: workout.orderedExercises.compactMap { exercise in
            let sets = exercise.orderedSets.map { (kind: $0.kind, isCompleted: $0.isCompleted) }
            // A deleted exercise has no sets, and must not reach the lookup.
            return sets.isEmpty ? nil : (definition: definition(exercise), sets: sets)
        })
    }

    /// A routine, where nothing is done yet.
    public init(_ draft: RoutineDraft, definition: (String) -> ExerciseDefinition?) {
        self.init(exercises: draft.exercises.map { exercise in
            (definition: definition(exercise.exerciseID),
             sets: exercise.sets.map { (kind: $0.kind, isCompleted: false) })
        })
    }
}
