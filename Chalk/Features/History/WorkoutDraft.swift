import ChalkCore
import Foundation
import SwiftData

enum WorkoutDraftError: LocalizedError, Equatable {
    case notANumber(String), notWholeReps(String), emptySet(exercise: String), noExercises

    var errorDescription: String? {
        switch self {
        case .notANumber(let text): String(localized: "“\(text)” is not a number.")
        case .notWholeReps(let text): String(localized: "“\(text)” is not a whole number of reps.")
        case .emptySet(let exercise): String(localized: "Fill in or delete the empty set of \(exercise).")
        case .noExercises: String(localized: "A workout needs at least one exercise. To remove it from your history, delete the workout.")
        }
    }
}

/// A finished workout being edited. Nothing reaches the database before `save`.
struct WorkoutDraft: Equatable, Identifiable {
    struct Exercise: Equatable, Identifiable {
        /// The stored exercise's ID, or a new one if it was added here.
        let id: UUID
        let isNew: Bool
        let exerciseID: String
        let name: String
        let style: TrackingStyle
        let supersetID: UUID?
        var sets: [SetDraft]
    }

    let id = UUID()
    /// The units the numbers were written in. Kept here because the setting can change in another window.
    let weightUnit: WeightUnit
    let distanceUnit: DistanceUnit
    var title: String
    var notes: String
    /// Moving the start moves the end with it, as in Calendar.
    var startedAt: Date {
        didSet { endedAt += startedAt.timeIntervalSince(oldValue) }
    }
    var endedAt: Date {
        didSet { if endedAt < startedAt { endedAt = startedAt } }
    }
    var exercises: [Exercise]

    init(_ workout: Workout, library: ExerciseLibrary, weightUnit: WeightUnit, distanceUnit: DistanceUnit) {
        self.weightUnit = weightUnit
        self.distanceUnit = distanceUnit
        title = workout.title
        notes = workout.notes
        startedAt = workout.startedAt
        endedAt = max(workout.startedAt, workout.endedAt ?? workout.startedAt)
        exercises = workout.orderedExercises.map { exercise in
            let definition = library.definition(for: exercise)
            return Exercise(
                id: exercise.id, isNew: false, exerciseID: exercise.exerciseID, name: definition.name,
                style: SetValues.style(for: exercise.orderedSets.map(SetValues.init), preferred: definition.tracking),
                supersetID: exercise.supersetID,
                sets: exercise.orderedSets.map {
                    SetDraft($0, weightUnit: weightUnit, distanceUnit: distanceUnit)
                })
        }
    }

    /// Whether a neighbouring exercise belongs to the same superset.
    func isInSuperset(_ exercise: Exercise) -> Bool {
        guard let superset = exercise.supersetID,
              let index = exercises.firstIndex(where: { $0.id == exercise.id }) else { return false }
        return [index - 1, index + 1].contains { exercises.indices.contains($0) && exercises[$0].supersetID == superset }
    }

    // MARK: Editing

    mutating func add(_ definitions: [ExerciseDefinition]) {
        exercises += definitions.map {
            Exercise(
                id: UUID(), isNew: true, exerciseID: $0.id, name: $0.name, style: $0.tracking,
                supersetID: nil, sets: [SetDraft()])
        }
    }

    /// Adds a set that starts with the values of the last one.
    mutating func addSet(to exerciseID: Exercise.ID) {
        guard let index = exercises.firstIndex(where: { $0.id == exerciseID }) else { return }
        exercises[index].sets.append(exercises[index].sets.last?.copy() ?? SetDraft())
    }

    /// Removing the last set removes the exercise too, since a finished workout has no empty ones.
    mutating func removeSet(_ setID: SetDraft.ID, from exerciseID: Exercise.ID) {
        guard let index = exercises.firstIndex(where: { $0.id == exerciseID }) else { return }
        exercises[index].sets.removeAll { $0.id == setID }
        if exercises[index].sets.isEmpty { exercises.remove(at: index) }
    }

    mutating func removeExercise(_ id: Exercise.ID) {
        exercises.removeAll { $0.id == id }
    }

    // MARK: Saving

    /// Checks everything first, then writes all changes in one save, so a draft with a mistake changes nothing. Values that did not change are not written.
    func save(to workout: Workout, in store: WorkoutSessionStore) throws {
        if exercises.isEmpty, !workout.orderedExercises.isEmpty { throw WorkoutDraftError.noExercises }
        var values: [SetDraft.ID: SetValues] = [:]
        for exercise in exercises {
            for set in exercise.sets {
                let resolved = try set.values(weightUnit: weightUnit, distanceUnit: distanceUnit)
                if resolved == .empty, set.isNew || set.isEdited {
                    throw WorkoutDraftError.emptySet(exercise: exercise.name)
                }
                values[set.id] = resolved
            }
        }

        try store.edit(workout) { workout in
            workout.update(\.title, to: title.trimmingCharacters(in: .whitespacesAndNewlines))
            workout.update(\.notes, to: notes)
            moveTimes(of: workout)

            let kept = Set(exercises.map(\.id))
            for exercise in workout.orderedExercises where !kept.contains(exercise.id) {
                workout.exercises?.removeAll { $0 === exercise }
                store.context.delete(exercise)
            }
            let stored = Dictionary(workout.orderedExercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for (index, draft) in exercises.enumerated() {
                let exercise: WorkoutExercise
                if let existing = stored[draft.id] {
                    exercise = existing
                } else {
                    exercise = WorkoutExercise(exerciseID: draft.exerciseID, exerciseName: draft.name)
                    exercise.workout = workout
                }
                exercise.update(\.sortIndex, to: index)
                write(draft.sets, values: values, to: exercise, endedAt: endedAt, context: store.context)
            }
        }
    }

    private func write(
        _ drafts: [SetDraft], values: [SetDraft.ID: SetValues], to exercise: WorkoutExercise,
        endedAt: Date, context: ModelContext
    ) {
        let kept = Set(drafts.map(\.id))
        for set in exercise.orderedSets where !kept.contains(set.id) {
            exercise.sets?.removeAll { $0 === set }
            context.delete(set)
        }
        let stored = Dictionary(exercise.orderedSets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lastCompleted: Date?
        for (index, draft) in drafts.enumerated() {
            let set: WorkoutSet
            if let existing = stored[draft.id] {
                set = existing
            } else {
                set = WorkoutSet(completedAt: lastCompleted ?? endedAt)
                set.exercise = exercise
            }
            let new = values[draft.id] ?? .empty
            set.update(\.sortIndex, to: index)
            set.update(\.kindRaw, to: draft.kind.rawValue)
            set.update(\.rpe, to: draft.rpe)
            set.update(\.weightKilograms, to: new.weightKilograms)
            set.update(\.reps, to: new.reps)
            set.update(\.durationSeconds, to: new.durationSeconds)
            set.update(\.distanceMeters, to: new.distanceMeters)
            lastCompleted = set.completedAt ?? lastCompleted
        }
    }

    /// Changes start and end. Sets that would fall outside move along with the start.
    private func moveTimes(of workout: Workout) {
        guard workout.startedAt != startedAt || workout.endedAt != endedAt else { return }
        let shift = startedAt.timeIntervalSince(workout.startedAt)
        workout.update(\.startedAt, to: startedAt)
        workout.update(\.endedAt, to: endedAt)
        let completed = workout.completedSets
        let range = startedAt...endedAt
        guard !completed.allSatisfy({ range.contains($0.completedAt!) }) else { return }
        for set in completed {
            let moved = set.completedAt!.addingTimeInterval(shift)
            set.update(\.completedAt, to: min(max(moved, startedAt), endedAt))
        }
    }
}

private extension PersistentModel {
    /// Leaves the property alone when nothing changed, so the model is not marked as modified.
    func update<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Self, Value>, to value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }
}
