import Foundation
import SwiftData

/// The only place routines are created, changed or deleted.
/// Every call saves before returning. If saving fails, the change is undone and the error is thrown.
@MainActor
public struct RoutineStore {
    private let context: ModelContext

    /// The order routines are shown in.
    public static let sortOrder = [SortDescriptor(\Routine.sortIndex), SortDescriptor(\Routine.createdAt)]

    public init(context: ModelContext) {
        self.context = context
    }

    public func all() throws -> [Routine] {
        try context.fetch(FetchDescriptor<Routine>(sortBy: Self.sortOrder))
    }

    /// Writes a draft to `routine`, or to a new routine at the end of the list when it is `nil` or was deleted.
    @discardableResult
    public func save(_ draft: RoutineDraft, to routine: Routine? = nil) throws -> Routine {
        try commit(changing: [routine].compactMap(\.self)) {
            if let routine, routine.modelContext != nil, !routine.isDeleted {
                write(draft, to: routine)
                return routine
            }
            return try insert(draft)
        }
    }

    /// Adds a copy directly below the original.
    @discardableResult
    public func duplicate(_ routine: Routine) throws -> Routine {
        var order = try all()
        return try commit(changing: order) {
            var draft = RoutineDraft(routine)
            draft.name = String(localized: "\(routine.name) Copy", bundle: .module)
            let copy = try insert(draft)
            order.insert(copy, at: (order.firstIndex { $0 === routine } ?? order.count - 1) + 1)
            number(order)
            return copy
        }
    }

    /// Makes a routine from what was done in a finished workout.
    @discardableResult
    public func create(from workout: Workout, name: String? = nil) throws -> Routine {
        var draft = RoutineDraft(workout)
        if let name { draft.name = name }
        return try save(draft)
    }

    /// Deletes the routine for good. Workouts started from it are kept. Ask the user first.
    public func delete(_ routine: Routine) throws {
        try commit(changing: []) { context.delete(routine) }
    }

    /// Stores the order of the given list, which should hold every routine.
    public func reorder(_ routines: [Routine]) throws {
        try commit(changing: routines) { number(routines) }
    }

    // MARK: Helpers

    private func insert(_ draft: RoutineDraft) throws -> Routine {
        let routine = Routine(name: "", sortIndex: (try all().last?.sortIndex ?? -1) + 1)
        context.insert(routine)
        write(draft, to: routine)
        return routine
    }

    private func number(_ routines: [Routine]) {
        for (index, routine) in routines.enumerated() where routine.sortIndex != index { routine.sortIndex = index }
    }

    /// Updates exercises and sets that already exist, adds new ones and deletes the rest.
    private func write(_ draft: RoutineDraft, to routine: Routine) {
        routine.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        routine.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)

        var unused = routine.orderedExercises
        for (index, source) in draft.exercises.enumerated() {
            let exercise: RoutineExercise
            if let match = unused.firstIndex(where: { $0.id == source.id }) {
                exercise = unused.remove(at: match)
            } else {
                exercise = RoutineExercise(exerciseID: source.exerciseID, exerciseName: source.name)
                exercise.routine = routine
            }
            exercise.sortIndex = index
            exercise.supersetID = source.supersetID
            exercise.notes = source.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            write(source.sets, to: exercise)
        }
        routine.exercises?.removeAll { exercise in unused.contains { $0 === exercise } }
        unused.forEach(context.delete)
    }

    private func write(_ sets: [RoutineDraft.ExerciseSet], to exercise: RoutineExercise) {
        var unused = exercise.orderedSets
        for (index, source) in sets.enumerated() {
            let set: RoutineSet
            if let match = unused.firstIndex(where: { $0.id == source.id }) {
                set = unused.remove(at: match)
            } else {
                set = RoutineSet()
                set.exercise = exercise
            }
            set.sortIndex = index
            apply(source, to: set)
        }
        exercise.sets?.removeAll { set in unused.contains { $0 === set } }
        unused.forEach(context.delete)
    }

    private func apply(_ values: RoutineDraft.ExerciseSet, to set: RoutineSet) {
        let reps = values.orderedReps
        set.kind = values.kind
        set.weightKilograms = values.weightKilograms
        set.targetRepsLower = reps.lower
        set.targetRepsUpper = reps.upper
        set.durationSeconds = values.durationSeconds
        set.distanceMeters = values.distanceMeters
    }

    /// Pass the routines whose values change. On iOS 18 `rollback` drops the changes from the context
    /// but leaves the new values in models that are already loaded. They are put back by hand,
    /// and a second `rollback` keeps that from counting as a new change.
    private func commit<Value>(changing routines: [Routine], _ change: () throws -> Value) throws -> Value {
        let restore = routines.filter { $0.modelContext != nil }.map(restorer)
        do {
            let value = try change()
            try context.save()
            return value
        } catch {
            context.rollback()
            restore.forEach { $0() }
            context.rollback()
            throw error
        }
    }

    /// Remembers every value `write` and `number` can change.
    private func restorer(of routine: Routine) -> () -> Void {
        let (name, notes, sortIndex) = (routine.name, routine.notes, routine.sortIndex)
        let exercises = routine.orderedExercises.map { exercise in
            (exercise, exercise.sortIndex, exercise.supersetID, exercise.notes,
             exercise.orderedSets.map { ($0, $0.sortIndex, RoutineDraft.ExerciseSet($0)) })
        }
        return {
            routine.exercises = exercises.map(\.0)
            (routine.name, routine.notes, routine.sortIndex) = (name, notes, sortIndex)
            for (exercise, sortIndex, supersetID, notes, sets) in exercises {
                exercise.sets = sets.map(\.0)
                (exercise.sortIndex, exercise.supersetID, exercise.notes) = (sortIndex, supersetID, notes)
                for (set, sortIndex, values) in sets {
                    set.sortIndex = sortIndex
                    apply(values, to: set)
                }
            }
        }
    }
}
