import Foundation

extension WorkoutSnapshot {
    /// - Parameters:
    ///   - previous: completed sets from the last time, by exercise ID.
    ///   - restSeconds: the rest time by exercise ID.
    ///   - isLighter: `nil` for a workout that is not from a plan.
    ///   - advice: what progression advises for an exercise.
    @MainActor
    public init(
        _ workout: Workout, units: DisplayUnits, savesToHealth: Bool, startsRest: Bool, rest: Rest?,
        definition: (WorkoutExercise) -> ExerciseDefinition,
        previous: (String) -> [WorkoutSet], restSeconds: (String) -> Double,
        isLighter: Bool? = nil, advice: (WorkoutExercise) -> ProgressionReader.Reading? = { _ in nil }
    ) {
        self.init(
            id: workout.id, title: workout.title, startedAt: workout.startedAt, units: units,
            savesToHealth: savesToHealth, recorder: workout.healthRecorder, startsRest: startsRest, rest: rest,
            isLighter: isLighter,
            exercises: workout.orderedExercises.map { exercise in
                let definition = definition(exercise)
                let sets = exercise.orderedSets
                let matches = Self.match(sets.map(\.kind), with: previous(exercise.exerciseID).map { ($0.kind, $0.watchValues) })
                let reading = advice(exercise)
                return Exercise(
                    id: exercise.id, name: definition.name, tracking: definition.tracking,
                    supersetID: exercise.supersetID, restSeconds: restSeconds(exercise.exerciseID),
                    advice: reading.map {
                        Advice(
                            weightKilograms: $0.suggestion.weightKilograms, isLighter: $0.isLighter,
                            comesFirst: $0.comesFirst, hasOwnWeights: $0.hasOwnWeights,
                            message: $0.suggestion.message(unit: units.weight))
                    },
                    sets: zip(sets, matches).map { set, previous in
                        let advised = reading?.values(for: set, in: exercise)
                        return Set(
                            id: set.id, kind: set.kind, values: set.watchValues, previous: previous,
                            advised: advised.flatMap { values in
                                values.weightKilograms == nil && values.reps == nil
                                    ? nil : WatchSetValues(weightKilograms: values.weightKilograms, reps: values.reps)
                            },
                            targetRepsLower: set.targetRepsLower, targetRepsUpper: set.targetRepsUpper,
                            isCompleted: set.isCompleted)
                    })
            })
    }

    /// Pairs the first warm-up with last time's first warm-up, and the other sets likewise.
    static func match(_ kinds: [SetKind], with previous: [(SetKind, WatchSetValues)]) -> [WatchSetValues?] {
        var warmUps = previous.filter { $0.0 == .warmUp }.map(\.1)[...]
        var others = previous.filter { $0.0 != .warmUp }.map(\.1)[...]
        return kinds.map { $0 == .warmUp ? warmUps.popFirst() : others.popFirst() }
    }
}

extension ChalkSchemaV1.WorkoutSet {
    public var watchValues: WatchSetValues {
        get {
            WatchSetValues(
                weightKilograms: weightKilograms, reps: reps,
                durationSeconds: durationSeconds, distanceMeters: distanceMeters)
        }
        set {
            weightKilograms = newValue.weightKilograms
            reps = newValue.reps
            durationSeconds = newValue.durationSeconds
            distanceMeters = newValue.distanceMeters
        }
    }
}
