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
            if let chosen = routine.goal { return chosen }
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
    /// - Parameters:
    ///   - reader: Works out which of the draft's start numbers differ from what would come next anyway. Only
    ///     those are stored. `nil` leaves stored ones as they are.
    @discardableResult
    public func save(
        _ draft: RoutineDraft, to routine: Routine? = nil, reader: ProgressionReader? = nil, at date: Date = .now,
        definition: (String) -> ExerciseDefinition? = { _ in nil }
    ) throws -> Routine {
        if let routine, routine.modelContext != nil, try context.refetch(routine) {
            // Read first, so that a failing fetch leaves everything untouched.
            let changes = try reader.map { try startChanges(draft, routine, $0, at: date, definition) } ?? .init()
            write(draft, to: routine, changes: changes)
            try commit()
            return routine
        }
        let changes = try reader.map { try startChanges(draft, nil, $0, at: date, definition) } ?? .init()
        let routine = insert(draft, at: try nextSortIndex(), changes: changes)
        try commit(new: routine)
        return routine
    }

    /// What has to happen to stored start numbers, by the ID of the draft's set.
    struct StartChanges {
        var outdated: Set<UUID> = []
        var new: [UUID: SetStart] = [:]
    }

    /// Start numbers are only stored for an exercise whose numbers would otherwise be different, because the user
    /// typed one, or because a new rep range would change them. Then all its sets keep what was on the screen.
    private func startChanges(
        _ draft: RoutineDraft, _ routine: Routine?, _ reader: ProgressionReader, at date: Date,
        _ definition: (String) -> ExerciseDefinition?
    ) throws -> StartChanges {
        func differ(_ set: RoutineDraft.ExerciseSet, _ numbers: ProgressionReader.SetNumbers) -> Bool {
            if let reps = set.startReps, reps != numbers.reps { return true }
            guard let weight = set.startWeightKilograms else { return false }
            return numbers.weightKilograms.map { abs($0 - weight) > 0.001 } ?? true
        }
        let typed = try routine.map(context.pendingStarts) ?? [:]
        var changes = StartChanges()
        for exercise in draft.exercises {
            guard let definition = definition(exercise.exerciseID), ProgressionReader.countsReps(definition),
                  exercise.sets.contains(where: { $0.startReps != nil || $0.startWeightKilograms != nil }) else { continue }
            func isAsShown(typed: [UUID: SetStart]) throws -> Bool {
                let numbers = try reader.numbers(for: exercise, in: draft, definition: definition, typed: typed, now: date)
                return !zip(exercise.sets, numbers).contains(where: differ)
            }
            let ids = exercise.sets.map(\.id)
            let hasTyped = ids.contains { typed[$0] != nil }
            if try isAsShown(typed: [:]) {
                if hasTyped { changes.outdated.formUnion(ids) }
            } else if try !hasTyped || !isAsShown(typed: typed) {
                changes.outdated.formUnion(ids)
                for set in exercise.sets {
                    changes.new[set.id] = SetStart(
                        reps: set.startReps, weightKilograms: set.startWeightKilograms, chosenAt: date)
                }
            }
        }
        return changes
    }

    /// Adds a copy directly below the original.
    @discardableResult
    public func duplicate(_ routine: Routine) throws -> Routine {
        // Deleted on another device: there is nothing left to copy.
        guard try context.refetch(routine) else { return routine }
        var draft = RoutineDraft(routine)
        let changes = StartChanges(new: try context.pendingStarts(of: routine))
        draft.goal = routine.goal
        draft.name = String(localized: "\(routine.name) Copy", bundle: .module)
        var order = try all()
        let copy = insert(draft, at: try nextSortIndex(), changes: changes)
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
        remove([routine])
        try commit()
    }

    /// Deletes routines without saving, for stores that save it together with other things.
    func remove(_ routines: [Routine]) { routines.forEach(context.delete) }

    /// Stores the order of the given list, which should hold every routine.
    public func reorder(_ routines: [Routine]) throws {
        // Reads them anew, so that numbering them does not undo changes made elsewhere, and leaves out deleted ones.
        let stored = Set(try all().map(\.persistentModelID))
        number(routines.filter { stored.contains($0.persistentModelID) })
        try commit()
    }

    // MARK: Helpers

    /// The place at the end of the list.
    func nextSortIndex() throws -> Int { (try all().last?.sortIndex ?? -1) + 1 }

    /// Adds a routine without saving, for stores that save it together with other things.
    func insert(_ draft: RoutineDraft, at sortIndex: Int, changes: StartChanges = .init()) -> Routine {
        let routine = Routine(name: "", sortIndex: sortIndex)
        context.insert(routine)
        write(draft, to: routine, changes: changes)
        return routine
    }

    private func number(_ routines: [Routine]) {
        for (index, routine) in routines.enumerated() where routine.sortIndex != index { routine.sortIndex = index }
    }

    /// Updates exercises and sets that already exist, adds new ones and deletes the rest. A draft without a goal leaves
    /// the routine's as it is.
    func write(_ draft: RoutineDraft, to routine: Routine, changes: StartChanges = .init()) {
        if let goal = draft.goal, goal != routine.goal { routine.goal = goal }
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
            for (source, set) in zip(source.sets, write(source.sets, to: exercise)) {
                if let new = changes.new[source.id] {
                    set.start = new
                } else if changes.outdated.contains(source.id) {
                    set.start = nil
                }
            }
        }
        routine.exercises?.removeAll { exercise in unused.contains { $0 === exercise } }
        unused.forEach(context.delete)
    }

    /// Returns the stored sets, in the same order.
    private func write(_ sets: [RoutineDraft.ExerciseSet], to exercise: RoutineExercise) -> [RoutineSet] {
        var unused = exercise.orderedSets
        let written = sets.enumerated().map { index, source -> RoutineSet in
            let set: RoutineSet
            if let match = unused.firstIndex(where: { $0.id == source.id }) {
                set = unused.remove(at: match)
            } else {
                set = RoutineSet()
                exercise.append(set)
            }
            set.sortIndex = index
            apply(source, to: set)
            return set
        }
        exercise.sets?.removeAll { set in unused.contains { $0 === set } }
        unused.forEach(context.delete)
        return written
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
            remove([routine])
            throw error
        }
    }
}
