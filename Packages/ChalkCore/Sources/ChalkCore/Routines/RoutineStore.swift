import Foundation
import SwiftData

/// The only place routines are created, changed or deleted.
/// Every call saves before returning. If saving fails, `SaveError` is thrown. An update, deletion or new order
/// stays in memory and is saved with the next change. A new routine is removed again, so the caller can retry.
@MainActor
public struct RoutineStore {
    private let context: ModelContext
    private let save: (ModelContext) throws -> Void

    /// The order routines are shown in.
    public static let sortOrder = [SortDescriptor(\Routine.sortIndex), SortDescriptor(\Routine.createdAt)]

    public init(context: ModelContext) {
        self.init(context: context) { try $0.save() }
    }

    /// Tests pass their own `save` to make it fail.
    init(context: ModelContext, save: @escaping (ModelContext) throws -> Void) {
        self.context = context
        self.save = save
    }

    /// The goal to start from: the one chosen for the routine, or else its plan's. A routine without either, or a
    /// new one, starts from the goal of the plan up next, or from general fitness when there is no plan.
    public func goal(of routine: Routine?) throws -> PlanGoal {
        let plans = PlanStore(context: context)
        if let routine, !routine.wasDeleted {
            if let chosen = try context.goals(of: [routine.id]).last?.goal { return chosen }
            if let planned = try plans.plan(containing: routine.id)?.request?.goal { return planned }
        }
        return try plans.current()?.request?.goal ?? .generalFitness
    }

    /// How experienced the user said they are when they last built a plan.
    public func experience() throws -> PlanExperience {
        try PlanStore(context: context).current()?.request?.experience ?? .beginner
    }

    public func all() throws -> [Routine] {
        try context.fetch(FetchDescriptor<Routine>(sortBy: Self.sortOrder))
    }

    /// Writes a draft to `routine`, or to a new routine at the end of the list when it is `nil` or was deleted,
    /// here or on another device.
    @discardableResult
    public func save(_ draft: RoutineDraft, to routine: Routine? = nil) throws -> Routine {
        if let routine, routine.modelContext != nil, try context.refetch(routine) {
            // Read first, so that a failing fetch leaves everything untouched.
            let goals = try context.goals(of: [routine.id])
            write(draft, to: routine, goals: goals)
            try commit()
            return routine
        }
        let routine = try insert(draft)
        try commit(new: routine)
        return routine
    }

    /// Adds a copy directly below the original.
    @discardableResult
    public func duplicate(_ routine: Routine) throws -> Routine {
        // Deleted on another device: there is nothing left to copy.
        guard try context.refetch(routine) else { return routine }
        var draft = RoutineDraft(routine)
        draft.goal = try context.goals(of: [routine.id]).last?.goal
        draft.name = String(localized: "\(routine.name) Copy", bundle: .module)
        var order = try all()
        let copy = try insert(draft)
        order.insert(copy, at: (order.firstIndex { $0 === routine } ?? order.count - 1) + 1)
        number(order)
        try commit(new: copy)
        return copy
    }

    /// Makes a routine from what was done in a finished workout.
    @discardableResult
    public func create(from workout: Workout, name: String? = nil) throws -> Routine {
        guard try context.refetch(workout) else { throw SessionError.deleted }
        var draft = RoutineDraft(workout)
        if let name { draft.name = name }
        return try save(draft)
    }

    /// Deletes the routine for good. Workouts started from it are kept. Ask the user first.
    public func delete(_ routine: Routine) throws {
        guard try context.refetch(routine) else { return }
        try remove([routine])
        try commit()
    }

    /// Deletes routines and their goals without saving, for stores that save it together with other things.
    func remove(_ routines: [Routine]) throws {
        try context.goals(of: routines.map(\.id)).forEach(context.delete)
        routines.forEach(context.delete)
    }

    /// Stores the order of the given list, which should hold every routine.
    public func reorder(_ routines: [Routine]) throws {
        // Reads them anew, so that numbering them does not undo changes made elsewhere, and leaves out deleted ones.
        let stored = Set(try all().map(\.persistentModelID))
        number(routines.filter { stored.contains($0.persistentModelID) })
        try commit()
    }

    // MARK: Helpers

    private func insert(_ draft: RoutineDraft) throws -> Routine {
        insert(draft, at: try nextSortIndex())
    }

    /// The place at the end of the list.
    func nextSortIndex() throws -> Int { (try all().last?.sortIndex ?? -1) + 1 }

    /// Adds a routine without saving, for stores that save it together with other things.
    func insert(_ draft: RoutineDraft, at sortIndex: Int) -> Routine {
        let routine = Routine(name: "", sortIndex: sortIndex)
        context.insert(routine)
        write(draft, to: routine)
        return routine
    }

    private func number(_ routines: [Routine]) {
        for (index, routine) in routines.enumerated() where routine.sortIndex != index { routine.sortIndex = index }
    }

    /// Updates exercises and sets that already exist, adds new ones and deletes the rest.
    /// - Parameter goals: The ones stored for the routine. The draft's replaces them, unless it has none.
    func write(_ draft: RoutineDraft, to routine: Routine, goals: [RoutineGoal] = []) {
        if let goal = draft.goal, goal != goals.last?.goal {
            goals.forEach(context.delete)
            context.insert(RoutineGoal(routineID: routine.id, goal: goal))
        }
        routine.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        routine.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)

        var unused = routine.orderedExercises
        for (index, source) in draft.exercises.enumerated() {
            let exercise: RoutineExercise
            if let match = unused.firstIndex(where: { $0.id == source.id }) {
                exercise = unused.remove(at: match)
            } else {
                exercise = RoutineExercise(exerciseID: source.exerciseID, exerciseName: source.name)
                routine.append(exercise)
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
                exercise.append(set)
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

    /// Saves. A change that cannot be saved stays in memory; see `WorkoutSessionStore` for why.
    private func commit() throws {
        do { try save(context) } catch { throw SaveError(underlying: error) }
    }

    /// Saves a routine that was just inserted, or removes it again so that another try does not create it twice.
    private func commit(new routine: Routine) throws {
        do {
            try commit()
        } catch {
            try remove([routine])
            throw error
        }
    }
}
