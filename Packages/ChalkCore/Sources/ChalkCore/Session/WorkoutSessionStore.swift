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
    /// Sync removed the workout or routine while a screen still showed it.
    case deleted, routineDeleted

    public var title: String {
        switch self {
        case .alreadyActive: String(localized: "Workout in Progress", bundle: .module)
        case .noActiveWorkout: String(localized: "No Workout in Progress", bundle: .module)
        case .nothingLogged: String(localized: "No Sets Completed", bundle: .module)
        case .deleted: String(localized: "Workout Deleted", bundle: .module)
        case .routineDeleted: String(localized: "Routine Deleted", bundle: .module)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .alreadyActive: String(localized: "Finish or discard your current workout first.", bundle: .module)
        case .noActiveWorkout: String(localized: "There is no workout in progress.", bundle: .module)
        case .nothingLogged: String(localized: "Complete at least one set before finishing.", bundle: .module)
        case .deleted: String(localized: "This workout was deleted on another device.", bundle: .module)
        case .routineDeleted: String(localized: "This routine was deleted on another device.", bundle: .module)
        }
    }
}

/// The only place workouts are created, changed or deleted.
/// Every call saves before returning. If saving fails, the change stays in memory, everything carries on
/// as usual, and `SaveError` is thrown so the user can be told. The next change saves it too.
@MainActor @Observable
public final class WorkoutSessionStore {
    /// The workout this device has in progress. With sync, the store can also hold those of other devices.
    public private(set) var active: Workout? { didSet { activeID = active?.id } }
    /// Goes up when an adjustment or an answer about steadiness changes. Both are kept apart from the workout,
    /// so a screen showing them would not notice a change made on the watch.
    public internal(set) var planChanges = 0

    @ObservationIgnored public private(set) var context: ModelContext
    /// A context does not keep its container alive, and models are destroyed with it.
    @ObservationIgnored private var container: ModelContainer
    @ObservationIgnored private var observers: [any WorkoutObserver] = []
    /// Kept apart, so that it can be read once the model is gone.
    @ObservationIgnored private(set) var activeID: UUID?
    @ObservationIgnored private let defaults: UserDefaults?

    @ObservationIgnored private let save: (ModelContext) throws -> Void

    private static let rememberedKey = "activeWorkoutID"

    /// - Parameter defaults: Where this device remembers which workout it has in progress, so that it never takes
    ///   over another device's. Without it the newest unfinished one counts as this device's, which only holds for
    ///   a store that never syncs.
    public convenience init(context: ModelContext, defaults: UserDefaults? = nil) throws {
        try self.init(context: context, defaults: defaults) { try $0.save() }
    }

    /// Tests pass their own `save` to make it fail.
    init(context: ModelContext, defaults: UserDefaults? = nil, save: @escaping (ModelContext) throws -> Void) throws {
        self.context = context
        container = context.container
        self.defaults = defaults
        self.save = save
        context.autosaveEnabled = false
        try reload()
    }

    public func add(observer: any WorkoutObserver) { observers.append(observer) }

    /// Looks up the active workout again, for example after restoring a backup or an import from iCloud.
    /// One that was ended or deleted elsewhere stops being active, and observers are told it was discarded.
    /// - Parameter workoutID: An unfinished workout this device should take on, such as a restored one.
    ///   Ignored while another is active.
    public func reload(adopting workoutID: UUID? = nil) throws {
        if let workoutID, active == nil { remember(workoutID) }
        let previousID = activeID
        let found = try findActive()
        if let previousID, found?.id != previousID { letGo() }
        active = found
        if let found, found.id != previousID { notifyChange(of: found) }
    }

    /// Carries on with the same data in a container that was opened anew. Call `saveIfNeeded` first: what is not saved
    /// stays behind. Every model read before belongs to the old container, and no screen may still show one.
    public func move(to container: ModelContainer) throws {
        let old = self.container
        use(container)
        do { try reload() } catch {
            use(old)
            throw error
        }
        ReadCache.forget()
    }

    private func use(_ container: ModelContainer) {
        self.container = container
        context = container.mainContext
        context.autosaveEnabled = false
    }

    var rememberedID: UUID? { defaults?.string(forKey: Self.rememberedKey).flatMap { UUID(uuidString: $0) } }

    /// Written as empty rather than removed for `nil`, because only a device with no memory yet may adopt one.
    private func remember(_ workoutID: UUID?) {
        defaults?.set(workoutID?.uuidString ?? "", forKey: Self.rememberedKey)
    }

    private func findActive() throws -> Workout? {
        guard defaults?.string(forKey: Self.rememberedKey) != nil else {
            var descriptor = FetchDescriptor<Workout>(
                predicate: #Predicate { $0.endedAt == nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            descriptor.fetchLimit = 1
            let newest = try context.fetch(descriptor).first
            remember(newest?.id)
            return newest
        }
        guard let id = rememberedID else { return nil }
        // Ended ones are fetched too, so that every copy is read anew. Sync can leave two with one ID.
        let copies = try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id }))
            .filter(\.isActive)
        return copies.first { $0 === active } ?? copies.max { $0.lastActivity < $1.lastActivity }
    }

    private func letGo() {
        guard let id = activeID else { return }
        active = nil
        notify { $0.workoutDidDiscard(id: id) }
    }

    /// The active workout, read anew. One that another device ended or deleted stops being active.
    func current() throws -> Workout {
        guard let workout = active else { throw SessionError.noActiveWorkout }
        let isStored = try context.refetch(workout)
        if isStored, workout.isActive { return workout }
        letGo()
        throw isStored ? SessionError.noActiveWorkout : SessionError.deleted
    }

    /// Reads a workout or one of its parts anew, before anything is read from it or written to it.
    func require(_ model: some PersistentModel) throws {
        guard try context.refetch(model) else { throw SessionError.deleted }
    }

    // MARK: Starting

    @discardableResult
    public func startEmpty(title: String = "", at date: Date = .now) throws -> Workout {
        try start(Workout(title: title, startedAt: date)) { _ in }
    }

    @discardableResult
    public func start(_ routine: Routine, at date: Date = .now) throws -> Workout {
        guard try context.refetch(routine) else { throw SessionError.routineDeleted }
        let workout = Workout(title: routine.name, startedAt: date)
        workout.notes = routine.notes
        workout.routineID = routine.id
        // A weight saved in the routine is only a start. Once there is a history, that says what to lift, and a
        // weight filled in here would hide it. Warm-ups go by their own.
        let history = WorkoutHistory(context: context)
        let done = Dictionary(
            try Set(routine.orderedExercises.map(\.exerciseID)).map { ($0, try history.previousSets(for: $0)) },
            uniquingKeysWith: { first, _ in first })
        // The advice passes on what the user gave the working sets, so that they can still go lighter today.
        let typed = try context.pendingStarts(of: routine)
        func startingWeight(_ template: RoutineSet, _ exerciseID: String) -> Double? {
            if let weight = typed[template.id]?.weightKilograms {
                return AdvisedWeight.isWorking(template.kind) ? nil : weight
            }
            let isWarmUp = template.kind == .warmUp
            let hasHistory = done[exerciseID]?.contains { ($0.kind == .warmUp) == isWarmUp && $0.weightKilograms != nil }
            return hasHistory == true ? nil : template.weightKilograms
        }
        return try start(workout) { workout in
            for (index, source) in routine.orderedExercises.enumerated() {
                let exercise = WorkoutExercise(
                    exerciseID: source.exerciseID, exerciseName: source.exerciseName, sortIndex: index)
                exercise.supersetID = source.supersetID
                exercise.notes = source.notes
                workout.append(exercise)
                for (setIndex, template) in source.orderedSets.enumerated() {
                    let set = WorkoutSet(
                        sortIndex: setIndex, kind: template.kind,
                        weightKilograms: startingWeight(template, source.exerciseID),
                        durationSeconds: template.durationSeconds, distanceMeters: template.distanceMeters)
                    set.targetRepsLower = template.targetRepsLower
                    set.targetRepsUpper = template.targetRepsUpper
                    exercise.append(set)
                }
            }
        }
    }

    /// Starts a new workout with the same exercises and sets, none of them ticked off. The sets start with what was
    /// done that time, except working sets of a routine with a rep target: those get the next numbers, like the
    /// routine itself.
    @discardableResult
    public func startRepeat(of previous: Workout, at date: Date = .now) throws -> Workout {
        try require(previous)
        let workout = Workout(title: previous.title, startedAt: date)
        workout.routineID = previous.routineID
        return try start(workout) { workout in
            for (index, source) in previous.orderedExercises.enumerated() {
                let exercise = WorkoutExercise(
                    exerciseID: source.exerciseID, exerciseName: source.exerciseName, sortIndex: index)
                exercise.supersetID = source.supersetID
                workout.append(exercise)
                let movesOn = previous.routineID != nil
                    && ProgressionReader.range(source.orderedSets.filter(ProgressionReader.isWorking)) != nil
                for (setIndex, old) in source.orderedSets.enumerated() {
                    let set = old.copy(sortIndex: setIndex)
                    if movesOn, ProgressionReader.isWorking(set) { (set.weightKilograms, set.reps) = (nil, nil) }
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
            // Before saving: closed in between, the app still knows the workout is its own.
            remember(workout.id)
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
        try require(workout)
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
        try require(workout)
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
        try require(exercise)
        let last = exercise.orderedSets.last
        let index = (last?.sortIndex ?? -1) + 1
        let set = last?.copy(sortIndex: index) ?? WorkoutSet(sortIndex: index)
        if set.kind != .warmUp { set.kind = .working }
        try edit(owner(of: exercise)) { _ in exercise.append(set) }
        return set
    }

    public func setCompleted(_ completed: Bool, _ set: WorkoutSet, at date: Date = .now) throws {
        try require(set)
        guard let exercise = set.exercise else { return }
        try edit(owner(of: exercise)) { _ in set.completedAt = completed ? date : nil }
    }

    public func remove(_ set: WorkoutSet) throws {
        // Already removed elsewhere is what was wanted.
        guard try context.refetch(set), let exercise = set.exercise else { return }
        try edit(owner(of: exercise)) { _ in
            exercise.sets?.removeAll { $0 === set }
            context.delete(set)
        }
    }

    public func remove(_ exercise: WorkoutExercise) throws {
        guard try context.refetch(exercise) else { return }
        try edit(owner(of: exercise)) { workout in
            workout.exercises?.removeAll { $0 === exercise }
            context.delete(exercise)
        }
    }

    /// Puts exercises in the given order. Any that are left out keep their order and come first.
    public func reorderExercises(in workout: Workout, to order: [WorkoutExercise.ID]) throws {
        try require(workout)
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
        guard try context.refetch(exercise), exercise.exerciseID != definition.id else { return }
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
                exercise.sets?.removeAll { set in remaining.contains { $0 === set } }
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
        let workout = try current()
        guard !workout.completedSets.isEmpty else { throw SessionError.nothingLogged }
        let answers = try context.steadinessAnswers(for: workout.orderedExercises.map(\.id))
        let adjustments = try context.adjustments(for: [workout.id])
        try commit {
            for adjustment in adjustments { adjustment.removedData = nil }
            for exercise in workout.orderedExercises {
                let unfinished = exercise.orderedSets.filter { !$0.isCompleted }
                exercise.sets?.removeAll { set in unfinished.contains { $0 === set } }
                unfinished.forEach(context.delete)
            }
            let empty = workout.orderedExercises.filter { $0.orderedSets.isEmpty }
            workout.exercises?.removeAll { exercise in empty.contains { $0 === exercise } }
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
        // Only once stored: until then, a relaunch has to find the workout still in progress.
        remember(nil)
        return workout
    }

    /// Deletes the active workout for good. Ask the user first.
    public func discard() throws {
        let workout: Workout
        do {
            workout = try current()
        } catch SessionError.deleted {
            // Deleted on another device meanwhile, which is what was wanted.
            return
        }
        let id = workout.id
        try commit { try deleteWithRelated(workout) } then: {
            active = nil
            notify { $0.workoutDidDiscard(id: id) }
        }
        remember(nil)
    }

    /// Deletes a finished workout for good. Ask the user first.
    public func delete(_ workout: Workout) throws {
        guard try context.refetch(workout) else {
            if workout === active { letGo() }
            return
        }
        if workout === active, workout.isActive { return try discard() }
        let (id, healthKitID) = (workout.id, workout.healthKitID)
        try commit { try deleteWithRelated(workout) } then: {
            if workout === active { letGo() }
            notify { $0.finishedWorkoutDidDelete(id: id, healthKitID: healthKitID) }
        }
    }

    /// Stores the answer to "Did that feel steady?". `nil` removes it.
    public func setSteady(_ isSteady: Bool?, for exercise: WorkoutExercise) throws {
        guard try context.refetch(exercise) else { return }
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
        guard try context.refetch(workout) else { return }
        try commit { workout.healthKitID = healthKitID }
    }

    public func setHealthRecorder(_ recorder: HealthRecorder, for workout: Workout) throws {
        guard try context.refetch(workout) else { return }
        try commit { workout.healthRecorder = recorder }
    }

    // MARK: Helpers

    /// Deletes the answers about exercises that are no longer in the workout.
    private func delete(_ answers: [SteadinessAnswer], except workout: Workout) {
        let kept = Set(workout.orderedExercises.filter { !$0.isDeleted }.map(\.id))
        answers.filter { !kept.contains($0.workoutExerciseID) }.forEach(context.delete)
    }

    private func deleteWithRelated(_ workout: Workout) throws {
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

    private func notify(_ event: (any WorkoutObserver) -> Void) { observers.forEach(event) }
}

extension ChalkSchemaV1.Workout {
    /// When it was started, or a set of it was last ticked off.
    var lastActivity: Date { max(startedAt, completedSets.compactMap(\.completedAt).max() ?? startedAt) }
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
