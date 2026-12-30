import ChalkCore
import Foundation

/// What a list shows of one workout of a training partner.
nonisolated struct PartnerWorkout: TimelineWorkout, Sendable {
    struct ID: Hashable, Sendable {
        let partner: Partner.ID
        let workout: UUID
    }

    let id: ID
    let title: String
    let startedAt: Date
    let duration: TimeInterval
    let setCount: Int
    let exercises: [WorkoutSummary.Exercise]
    /// The built-in exercises, one of which can be on the cover.
    let coverExerciseIDs: [String]

    init(_ workout: SharedWorkout, partner: Partner.ID) {
        let definitions = workout.exercises.map { $0.definition() }
        id = ID(partner: partner, workout: workout.id)
        title = workout.displayTitle
        startedAt = workout.startedAt
        duration = workout.duration
        setCount = workout.exercises.reduce(0) { $0 + $1.sets.count }
        exercises = zip(workout.exercises, definitions).map { exercise, definition in
            // As in `WorkoutSummary`: without warm-ups, unless there was nothing else.
            let working = exercise.sets.filter { $0.kind != .warmUp }
            let sets = (working.isEmpty ? exercise.sets : working).map(SetValues.init)
            return WorkoutSummary.Exercise(
                id: definition.id, name: definition.name,
                style: SetValues.style(for: sets, preferred: definition.tracking), sets: sets)
        }
        coverExerciseIDs = definitions.filter { !$0.isCustom }.map(\.id)
    }

    /// Away from the main thread, because a partner can have years of workouts.
    @concurrent
    static func weeks(of partner: FollowedPartner) async -> [TimelineWeek<PartnerWorkout>] {
        TimelineWeek.group(partner.workouts.map { PartnerWorkout($0, partner: partner.id) })
    }
}

extension WorkoutDetail {
    init(_ workout: SharedWorkout) {
        let exercises = workout.exercises.map { (shared: $0, definition: $0.definition()) }
        let sets = exercises.flatMap(\.shared.sets)
        self.init(
            title: workout.displayTitle, notes: "", routineID: nil,
            startedAt: workout.startedAt, endedAt: workout.endedAt, duration: workout.duration,
            volumeKilograms: sets.filter { $0.kind != .warmUp }.reduce(0) { sum, set in
                let values = SetValues(set)
                return sum + LoggedSet(weightKilograms: values.weightKilograms, reps: values.reps).volumeKilograms
            },
            completedSetCount: sets.count,
            muscles: MuscleLoadSummary(exercises: exercises.map { exercise in
                (definition: exercise.definition, sets: exercise.shared.sets.map { (kind: $0.kind, isCompleted: true) })
            }),
            groups: Self.group(exercises.map {
                ($0.shared.supersetID, Exercise($0.shared, definition: $0.definition))
            }))
    }
}

private extension WorkoutDetail.Exercise {
    init(_ exercise: SharedWorkout.Exercise, definition: ExerciseDefinition) {
        let sets = WorkoutDetail.Line.numbered(exercise.sets.map { set in
            WorkoutDetail.Line(id: UUID(), kind: set.kind, rpe: nil, values: SetValues(set), isCompleted: true)
        })
        self.init(
            id: UUID(),
            picture: definition.isCustom ? .muscle(definition.primaryMuscles.first) : .exercise(id: definition.id),
            name: definition.name, notes: "",
            style: SetValues.style(for: sets.map(\.values), preferred: definition.tracking), sets: sets)
    }
}

private nonisolated extension SharedWorkout {
    var displayTitle: String {
        WorkoutTitle.text(
            title: title, startedAt: startedAt, primaryMuscles: exercises.flatMap { $0.definition().primaryMuscles })
    }

    var duration: TimeInterval { max(0, endedAt.timeIntervalSince(startedAt).plausible ?? 0) }
}

private nonisolated extension SharedWorkout.Exercise {
    /// From the catalog, or as the partner has it. Never from the user's own exercises: one of those can have the
    /// same ID, for example after both restored the same backup, and yet be something else by now.
    func definition(catalog: ExerciseCatalog = .bundled) -> ExerciseDefinition {
        catalog[exerciseID] ?? ExerciseDefinition(
            id: exerciseID, name: name, primaryMuscles: primaryMuscles, tracking: tracking, isCustom: true)
    }
}

private extension SetValues {
    nonisolated init(_ set: SharedWorkout.Set) {
        self.init(
            weightKilograms: set.weightKilograms?.plausible, reps: set.reps,
            durationSeconds: set.durationSeconds?.plausible, distanceMeters: set.distanceMeters?.plausible)
    }
}

private nonisolated extension Double {
    /// These numbers come from someone else's device, and `Duration` crashes on infinity and on very large ones.
    var plausible: Double? { abs(self) < 1e9 ? self : nil }
}
