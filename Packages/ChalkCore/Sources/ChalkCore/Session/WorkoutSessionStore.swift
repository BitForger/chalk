import Foundation
import Observation
import SwiftData

/// Told about workout changes after they have been saved. Health, the watch, the Live Activity and widgets use this.
@MainActor
public protocol WorkoutObserver: AnyObject {
    func workoutDidStart(_ workout: Workout)
    /// Sets or exercises of the active workout changed.
    func workoutDidChange(_ workout: Workout)
    func workoutDidFinish(_ workout: Workout)
    func workoutDidDiscard(id: UUID)
    /// A finished workout was edited from history.
    func finishedWorkoutDidChange(_ workout: Workout)
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?)
}

extension WorkoutObserver {
    public func workoutDidStart(_ workout: Workout) {}
    public func workoutDidChange(_ workout: Workout) {}
    public func workoutDidFinish(_ workout: Workout) {}
    public func workoutDidDiscard(id: UUID) {}
    public func finishedWorkoutDidChange(_ workout: Workout) {}
    public func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) {}
}

/// A change was made but could not be written to storage. It is kept in memory and saved with the next change.
public struct SaveError: LocalizedError {
    public let underlying: any Error

    public init(underlying: any Error) { self.underlying = underlying }

    public var errorDescription: String? {
        String(
            localized: "Your last change isn’t saved yet. Chalk will keep trying. Check that your device has free storage.",
            bundle: .module)
    }
}

/// Something new could not be stored and was removed again, so the user can simply try once more.
public struct NotCreatedError: LocalizedError {
    public init() {}

    public var errorDescription: String? {
        String(localized: "This couldn’t be saved. Check that your device has free storage, then try again.", bundle: .module)
    }
}

public enum SessionError: LocalizedError, Equatable {
    case alreadyActive, noActiveWorkout, nothingLogged
    /// Sync removed the workout while a screen still showed it.
    case deleted

    public var title: String {
        switch self {
        case .alreadyActive: String(localized: "Workout in Progress", bundle: .module)
        case .noActiveWorkout: String(localized: "No Workout in Progress", bundle: .module)
        case .nothingLogged: String(localized: "No Sets Completed", bundle: .module)
        case .deleted: String(localized: "Workout Deleted", bundle: .module)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .alreadyActive: String(localized: "Finish or discard your current workout first.", bundle: .module)
        case .noActiveWorkout: String(localized: "There is no workout in progress.", bundle: .module)
        case .nothingLogged: String(localized: "Complete at least one set before finishing.", bundle: .module)
        case .deleted: String(localized: "This workout was deleted on another device.", bundle: .module)
        }
    }
}

/// The only place workouts are created, changed or deleted.
/// Every call saves before returning. If saving fails, the change stays in memory, everything carries on
/// as usual, and `SaveError` is thrown so the user can be told. The next change saves it too.
@MainActor @Observable
public final class WorkoutSessionStore {
    public private(set) var active: Workout?
    /// Goes up when an adjustment or an answer about steadiness changes. Both are kept apart from the workout,
    /// so a screen showing them would not notice a change made on the watch.
    public internal(set) var planChanges = 0

    @ObservationIgnored public let context: ModelContext
    /// A context does not keep its container alive, and models are destroyed with it.
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private var observers: [any WorkoutObserver] = []

    @ObservationIgnored private let save: (ModelContext) throws -> Void

    public convenience init(context: ModelContext) throws {
        try self.init(context: context) { try $0.save() }
    }

    /// Tests pass their own `save` to make it fail.
    init(context: ModelContext, save: @escaping (ModelContext) throws -> Void) throws {
        self.context = context
        container = context.container
        self.save = save
        context.autosaveEnabled = false
        try reload()
    }

    public func add(observer: any WorkoutObserver) { observers.append(observer) }

    /// Looks up the active workout again, for example after restoring a backup.
    public func reload() throws {
        let hadActive = active != nil
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        active = try context.fetch(descriptor).first
        if !hadActive, let active { notifyChange(of: active) }
    }

    // MARK: Starting

    @discardableResult
    public func startEmpty(title: String = "", at date: Date = .now) throws -> Workout {
        try start(Workout(title: title, startedAt: date)) { _ in }
    }

    @discardableResult
    public func start(_ routine: Routine, at date: Date = .now) throws -> Workout {
        let workout = Workout(title: routine.name, startedAt: date)
        workout.notes = routine.notes
        workout.routineID = routine.id
        return try start(workout) { workout in
            for (index, source) in routine.orderedExercises.enumerated() {
                let exercise = WorkoutExercise(
                    exerciseID: source.exerciseID, exerciseName: source.exerciseName, sortIndex: index)
                exercise.supersetID = source.supersetID
                exercise.notes = source.notes
                workout.append(exercise)
                for (setIndex, template) in source.orderedSets.enumerated() {
                    let set = WorkoutSet(
                        sortIndex: setIndex, kind: template.kind, weightKilograms: template.weightKilograms,
                        durationSeconds: template.durationSeconds, distanceMeters: template.distanceMeters)
                    set.targetRepsLower = template.targetRepsLower
                    set.targetRepsUpper = template.targetRepsUpper
                    exercise.append(set)
                }
            }
        }
    }

    /// Starts a new workout with the same exercises and sets, none of them ticked off.
    @discardableResult
    public func startRepeat(of previous: Workout, at date: Date = .now) throws -> Workout {
        let workout = Workout(title: previous.title, startedAt: date)
        workout.routineID = previous.routineID
        return try start(workout) { workout in
            for (index, source) in previous.orderedExercises.enumerated() {
                let exercise = WorkoutExercise(
                    exerciseID: source.exerciseID, exerciseName: source.exerciseName, sortIndex: index)
                exercise.supersetID = source.supersetID
                workout.append(exercise)
                for (setIndex, old) in source.orderedSets.enumerated() {
                    let set = old.copy(sortIndex: setIndex)
                    exercise.append(set)
                }
            }
        }
    }

    private func start(_ workout: Workout, fill: (Workout) -> Void) throws -> Workout {
        guard active == nil else { throw SessionError.alreadyActive }
        try commit {
            context.insert(workout)
            fill(workout)
        } then: {
            active = workout
            notify { $0.workoutDidStart(workout) }
        }
        return workout
    }

    // MARK: Editing the active workout or a finished one

    /// Applies any change to a workout, saves it, and tells the observers.
    /// Order is repaired afterwards, so callers may insert, delete and move freely.
    /// `change` may only throw before it has changed anything.
    public func edit(_ workout: Workout, _ change: (Workout) throws -> Void) throws {
        guard !workout.wasDeleted else { throw SessionError.deleted }
        // Read first, so that a failing fetch leaves everything untouched.
        let answers = try context.steadinessAnswers(for: workout.orderedExercises.map(\.id))
        try commit {
            try change(workout)
            delete(answers, except: workout)
            for (index, exercise) in workout.orderedExercises.enumerated() {
                if exercise.sortIndex != index { exercise.sortIndex = index }
                for (setIndex, set) in exercise.orderedSets.enumerated() where set.sortIndex != setIndex {
                    set.sortIndex = setIndex
                }
            }
        } then: {
            notifyChange(of: workout)
        }
    }

    /// Adds an exercise with one empty set.
    @discardableResult
    public func addExercise(_ definition: ExerciseDefinition, to workout: Workout) throws -> WorkoutExercise {
        let exercise = WorkoutExercise(
            exerciseID: definition.id, exerciseName: definition.name,
            sortIndex: (workout.orderedExercises.last?.sortIndex ?? -1) + 1)
        try edit(workout) { workout in
            workout.append(exercise)
            exercise.append(WorkoutSet())
        }
        return exercise
    }

    /// Adds a set that starts with the values of the last one.
    @discardableResult
    public func addSet(to exercise: WorkoutExercise) throws -> WorkoutSet {
        let last = exercise.orderedSets.last
        let index = (last?.sortIndex ?? -1) + 1
        let set = last?.copy(sortIndex: index) ?? WorkoutSet(sortIndex: index)
        if set.kind != .warmUp { set.kind = .working }
        try edit(owner(of: exercise)) { _ in exercise.append(set) }
        return set
    }

    public func setCompleted(_ completed: Bool, _ set: WorkoutSet, at date: Date = .now) throws {
        guard let exercise = set.exercise else { return }
        try edit(owner(of: exercise)) { _ in set.completedAt = completed ? date : nil }
    }

    public func remove(_ set: WorkoutSet) throws {
        guard let exercise = set.exercise else { return }
        try edit(owner(of: exercise)) { _ in
            exercise.sets?.removeAll { $0 === set }
            context.delete(set)
        }
    }

    public func remove(_ exercise: WorkoutExercise) throws {
        try edit(owner(of: exercise)) { workout in
            workout.exercises?.removeAll { $0 === exercise }
            context.delete(exercise)
        }
    }

    /// Puts exercises in the given order. Any that are left out keep their order and come first.
    public func reorderExercises(in workout: Workout, to order: [WorkoutExercise.ID]) throws {
        let places = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let all = workout.orderedExercises
        let sorted = all.filter { places[$0.id] == nil }
            + all.filter { places[$0.id] != nil }.sorted { places[$0.id]! < places[$1.id]! }
        try edit(workout) { _ in
            for (index, exercise) in sorted.enumerated() { exercise.sortIndex = index }
        }
    }

    /// Swaps an exercise for another. With nothing ticked off it changes in place, keeping sets, targets and
    /// superset. Otherwise what was done stays, and the new exercise follows it with the sets still to do.
    public func replaceExercise(_ exercise: WorkoutExercise, with definition: ExerciseDefinition) throws {
        guard !exercise.wasDeleted, exercise.exerciseID != definition.id else { return }
        let sets = exercise.orderedSets
        let remaining = sets.filter { !$0.isCompleted }
        let adjustments = try exercise.workout.map { try context.adjustments(for: [$0.id]) } ?? []
        if remaining.count == sets.count {
            let answers = try context.steadinessAnswers(for: [exercise.id])
            try edit(owner(of: exercise)) { _ in
                answers.forEach(context.delete)
                exercise.exerciseID = definition.id
                exercise.exerciseName = definition.name
                for set in sets { clear(set, keeping: definition.tracking) }
                moveRemovedSets(
                    of: exercise.id, to: exercise.id, copies: [:], tracking: definition.tracking, in: adjustments)
            }
        } else if !remaining.isEmpty {
            try edit(owner(of: exercise)) { workout in
                for later in workout.orderedExercises where later.sortIndex > exercise.sortIndex {
                    later.sortIndex += 1
                }
                let next = WorkoutExercise(
                    exerciseID: definition.id, exerciseName: definition.name, sortIndex: exercise.sortIndex + 1)
                next.supersetID = exercise.supersetID
                workout.append(next)
                var copies: [UUID: UUID] = [:]
                for (index, old) in remaining.enumerated() {
                    let set = old.copy(sortIndex: index)
                    clear(set, keeping: definition.tracking)
                    next.append(set)
                    copies[old.id] = set.id
                }
                moveRemovedSets(
                    of: exercise.id, to: next.id, copies: copies, tracking: definition.tracking, in: adjustments)
                exercise.sets?.removeAll { !$0.isCompleted }
                remaining.forEach(context.delete)
            }
        }
    }

    /// Removes the numbers that belonged to another exercise. Times and distances are targets, so they stay
    /// when the new exercise records them.
    private func clear(_ set: WorkoutSet, keeping tracking: TrackingStyle) {
        set.weightKilograms = nil
        set.reps = nil
        set.rpe = nil
        if tracking != .duration && tracking != .distanceAndDuration { set.durationSeconds = nil }
        if tracking != .distanceAndDuration { set.distanceMeters = nil }
    }

    // MARK: Ending

    /// Ends the active workout. Sets that were not ticked off, and exercises left empty, are removed.
    @discardableResult
    public func finish(at date: Date = .now) throws -> Workout {
        guard let workout = active else { throw SessionError.noActiveWorkout }
        guard !workout.completedSets.isEmpty else { throw SessionError.nothingLogged }
        let answers = try context.steadinessAnswers(for: workout.orderedExercises.map(\.id))
        let adjustments = try context.adjustments(for: [workout.id])
        try commit {
            for adjustment in adjustments { adjustment.removedData = nil }
            for exercise in workout.orderedExercises {
                let unfinished = exercise.orderedSets.filter { !$0.isCompleted }
                exercise.sets?.removeAll { !$0.isCompleted }
                unfinished.forEach(context.delete)
            }
            let empty = workout.orderedExercises.filter { $0.orderedSets.isEmpty }
            workout.exercises?.removeAll { $0.orderedSets.isEmpty }
            empty.forEach(context.delete)
            delete(answers, except: workout)
            for (index, exercise) in workout.orderedExercises.enumerated() {
                exercise.sortIndex = index
                for (setIndex, set) in exercise.orderedSets.enumerated() { set.sortIndex = setIndex }
            }
            workout.endedAt = max(date, workout.startedAt)
        } then: {
            active = nil
            notify { $0.workoutDidFinish(workout) }
        }
        return workout
    }

    /// Deletes the active workout for good. Ask the user first.
    public func discard() throws {
        guard let workout = active else { throw SessionError.noActiveWorkout }
        let id = workout.id
        try commit { try deleteWithRelated(workout) } then: {
            active = nil
            notify { $0.workoutDidDiscard(id: id) }
        }
    }

    /// Deletes a finished workout for good. Ask the user first.
    public func delete(_ workout: Workout) throws {
        // Deleted on another device meanwhile, which is what was wanted.
        guard !workout.wasDeleted else { return }
        guard !workout.isActive else { return try discard() }
        let (id, healthKitID) = (workout.id, workout.healthKitID)
        try commit { try deleteWithRelated(workout) } then: {
            notify { $0.finishedWorkoutDidDelete(id: id, healthKitID: healthKitID) }
        }
    }

    /// Stores the answer to "Did that feel steady?". `nil` removes it.
    public func setSteady(_ isSteady: Bool?, for exercise: WorkoutExercise) throws {
        guard !exercise.wasDeleted else { return }
        let id = exercise.id
        let answers = try context.steadinessAnswers(for: [id])
        planChanges += 1
        try commit {
            guard let isSteady else { return answers.forEach(context.delete) }
            if let newest = answers.last {
                newest.isSteady = isSteady
                newest.answeredAt = .now
                answers.dropLast().forEach(context.delete)
            } else {
                context.insert(SteadinessAnswer(workoutExerciseID: id, isSteady: isSteady))
            }
        }
    }

    /// Records the Apple Health sample for a workout. Observers are not told, since nothing they show changed.
    public func setHealthKitID(_ healthKitID: UUID?, for workout: Workout) throws {
        guard !workout.wasDeleted else { return }
        try commit { workout.healthKitID = healthKitID }
    }

    public func setHealthRecorder(_ recorder: HealthRecorder, for workout: Workout) throws {
        guard !workout.wasDeleted else { return }
        try commit { workout.healthRecorder = recorder }
    }

    // MARK: Helpers

    /// Deletes the answers about exercises that are no longer in the workout.
    private func delete(_ answers: [SteadinessAnswer], except workout: Workout) {
        let kept = Set(workout.orderedExercises.filter { !$0.isDeleted }.map(\.id))
        answers.filter { !kept.contains($0.workoutExerciseID) }.forEach(context.delete)
    }

    func deleteWithRelated(_ workout: Workout) throws {
        let answers = try context.steadinessAnswers(for: workout.orderedExercises.map(\.id))
        let adjustments = try context.adjustments(for: [workout.id])
        answers.forEach(context.delete)
        adjustments.forEach(context.delete)
        context.delete(workout)
    }

    private func owner(of exercise: WorkoutExercise) throws -> Workout {
        guard let workout = exercise.workout else { throw SessionError.noActiveWorkout }
        return workout
    }

    /// Tries again to save changes that could not be saved earlier.
    public func saveIfNeeded() throws {
        guard context.hasChanges else { return }
        do { try save(context) } catch { throw SaveError(underlying: error) }
    }

    /// Changes the models, saves, then runs `then` even when saving failed, so memory and screen agree.
    ///
    /// Never call `ModelContext.rollback()` here. On iOS 18 it leaves changed values and removed
    /// children in the loaded models, and can crash on the next save.
    func commit(_ change: () throws -> Void, then: () -> Void = {}) throws {
        try change()
        let result = Result { try save(context) }
        then()
        if case .failure(let error) = result { throw SaveError(underlying: error) }
    }

    func notifyChange(of workout: Workout) {
        if workout.isActive {
            notify { $0.workoutDidChange(workout) }
        } else {
            notify { $0.finishedWorkoutDidChange(workout) }
        }
    }

    func notify(_ event: (any WorkoutObserver) -> Void) { observers.forEach(event) }
}

extension ChalkSchemaV1.WorkoutSet {
    /// The same values as a new, unfinished set.
    func copy(sortIndex: Int) -> WorkoutSet {
        let set = WorkoutSet(
            sortIndex: sortIndex, kind: kind, weightKilograms: weightKilograms, reps: reps,
            durationSeconds: durationSeconds, distanceMeters: distanceMeters)
        set.targetRepsLower = targetRepsLower
        set.targetRepsUpper = targetRepsUpper
        return set
    }
}
