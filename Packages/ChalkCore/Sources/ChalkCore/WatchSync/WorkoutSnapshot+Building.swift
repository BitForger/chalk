import Foundation

extension WorkoutSnapshot {
    /// - Parameters:
    ///   - previous: completed sets from the last time, by exercise ID.
    ///   - restSeconds: the rest time by exercise ID.
    @MainActor
    public init(
        _ workout: Workout, units: DisplayUnits, savesToHealth: Bool, startsRest: Bool, rest: Rest?,
        definition: (WorkoutExercise) -> ExerciseDefinition,
        previous: (String) -> [WorkoutSet], restSeconds: (String) -> Double
    ) {
        self.init(
            id: workout.id, title: workout.title, startedAt: workout.startedAt, units: units,
            savesToHealth: savesToHealth, recorder: workout.healthRecorder, startsRest: startsRest, rest: rest,
            exercises: workout.orderedExercises.map { exercise in
                let definition = definition(exercise)
                let sets = exercise.orderedSets
                let matches = Self.match(sets.map(\.kind), with: previous(exercise.exerciseID).map { ($0.kind, $0.watchValues) })
                return Exercise(
                    id: exercise.id, name: definition.name, tracking: definition.tracking,
                    supersetID: exercise.supersetID, restSeconds: restSeconds(exercise.exerciseID),
                    sets: zip(sets, matches).map { set, previous in
                        Set(
                            id: set.id, kind: set.kind, values: set.watchValues, previous: previous,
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
