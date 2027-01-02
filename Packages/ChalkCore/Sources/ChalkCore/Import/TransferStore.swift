import Foundation
import SwiftData

public enum RestoreMode: Sendable { case merge, replace }

public struct RestoreResult: Equatable, Sendable {
    public var addedWorkouts = 0
    public var addedRoutines = 0
    public var addedExercises = 0
    /// Workouts that were in Chalk already.
    public var knownWorkouts = 0
    /// The data that was replaced can be found in the safety copies. False if there was none.
    public var savedSafetyCopy = false
    /// The workout in progress that came with the backup. Pass it to `WorkoutSessionStore.reload(adopting:)`.
    public var activeWorkoutID: UUID?
}

public enum ExerciseChoice: Equatable, Sendable {
    case existing(ExerciseDefinition)
    /// Make a custom exercise with the imported name.
    case new
}

/// What importing would do, worked out without changing anything.
public struct ImportPlan: Sendable {
    public internal(set) var newWorkouts: [ImportedWorkout] = []
    public internal(set) var newRoutines: [ImportedRoutine] = []
    public internal(set) var knownWorkouts = 0
    public internal(set) var knownRoutines = 0
    /// Exercises that new workouts or routines need, and those the user made in the other app but never used.
    public internal(set) var exercises: [ImportedExercise] = []
    /// Suggested choices by `ImportedExercise.id`.
    public internal(set) var choices: [String: ExerciseChoice] = [:]

    public var isEmpty: Bool {
        newWorkouts.isEmpty && newRoutines.isEmpty && !choices.values.contains(.new)
    }

    /// First and last new workout.
    public var dateRange: ClosedRange<Date>? {
        guard let first = newWorkouts.map(\.startedAt).min(), let last = newWorkouts.map(\.startedAt).max() else { return nil }
        return first...last
    }
}

/// Backs up, restores and imports away from the main thread.
///
/// Every call uses its own context and saves once at the end, so a failure leaves the stored data as it was.
/// Afterwards call `WorkoutSessionStore.reload(adopting:)` and `ExerciseLibrary.reload()`.
public actor TransferStore {
    private let container: ModelContainer
    private let catalog: ExerciseCatalog
    private let safetyCopies: SafetyCopies
    private let plateSettings: ChalkBackup.PlateRecord?
    /// Lets tests fail at the last moment.
    var beforeSave: @Sendable () throws -> Void = {}

    /// - Parameter plateSettings: The current ones, for the backups made here. They are not in the store, so
    ///   whoever restores a backup also puts back its `plateSettings`.
    public init(
        container: ModelContainer, catalog: ExerciseCatalog = .bundled, safetyCopies: SafetyCopies = SafetyCopies(),
        plateSettings: ChalkBackup.PlateRecord? = nil
    ) {
        self.container = container
        self.catalog = catalog
        self.safetyCopies = safetyCopies
        self.plateSettings = plateSettings
    }

    func setBeforeSave(_ action: @escaping @Sendable () throws -> Void) { beforeSave = action }

    private func makeContext() -> ModelContext {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return context
    }

    // MARK: Writing files

    public func backup(at date: Date = .now) throws -> ChalkBackup {
        var backup = try ChalkBackup(context: makeContext(), createdAt: date)
        backup.plateSettings = plateSettings
        return backup
    }

    public func backupData(at date: Date = .now) throws -> Data {
        try backup(at: date).encoded()
    }

    public func csvData() throws -> Data {
        WorkoutCSV.data(for: try backup())
    }

    public func workoutCount() throws -> Int {
        try makeContext().fetchCount(FetchDescriptor<Workout>())
    }

    // MARK: Safety copies

    /// Keeps a copy of everything, for before a change that cannot be undone. False if there is nothing to keep.
    @discardableResult
    public func saveSafetyCopy(at date: Date = .now) throws -> Bool {
        let current = try backup(at: date)
        guard !current.isEmpty else { return false }
        try safetyCopies.save(current)
        return true
    }

    // MARK: Restoring

    /// - `merge` adds what is missing and leaves everything already stored as it is.
    /// - `replace` saves a safety copy, then swaps all data for the backup's. It refuses while this device has a
    ///   workout in progress, or another one was started in the last day.
    /// - Parameters:
    ///   - ownWorkoutID: The workout this device has in progress.
    ///   - stampsDates: Whether `ChalkStore.stampDates` has run on this store. Items new to it then get a date of
    ///     their own, as that gave the others.
    public func restore(
        _ backup: ChalkBackup, mode: RestoreMode, ownWorkoutID: UUID? = nil, stampsDates: Bool = false, now: Date = .now
    ) throws -> RestoreResult {
        let context = makeContext()
        let unfinished = try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil }))
        var added = backup
        var replaced = StoredDates()
        var result = RestoreResult()

        switch mode {
        case .replace:
            // Sync brings the workouts of other devices too. One left there long ago must not block this for good.
            let dayAgo = now.addingTimeInterval(-24 * 60 * 60)
            if unfinished.contains(where: { $0.id == ownWorkoutID }) { throw TransferError.workoutInProgress }
            if unfinished.contains(where: { $0.startedAt > dayAgo }) { throw TransferError.workoutOnAnotherDevice }
            result.savedSafetyCopy = try saveSafetyCopy(at: now)
            added = backup.repaired()
            replaced = try StoredDates(context)
            try deleteEverything(in: context)
        case .merge:
            let known = try KnownWorkouts(context)
            let routineIDs = Set(try context.fetch(FetchDescriptor<Routine>()).map(\.id))
            let customIDs = Set(try context.fetch(FetchDescriptor<CustomExercise>()).map(\.exerciseID))
            let preferenceIDs = Set(try context.fetch(FetchDescriptor<ExercisePreference>()).map(\.exerciseID))
            let planIDs = Set(try context.fetch(FetchDescriptor<TrainingPlan>()).map(\.id))
            let avoidedIDs = Set(try context.fetch(FetchDescriptor<AvoidedExercise>()).map(\.exerciseID))
            let answeredIDs = Set(try context.fetch(FetchDescriptor<SteadinessAnswer>()).map(\.workoutExerciseID))
            added.plans.removeAll { planIDs.contains($0.id) }
            added.avoidedExercises.removeAll { avoidedIDs.contains($0.exerciseID) }
            added.steadinessAnswers.removeAll { answeredIDs.contains($0.workoutExerciseID) }
            added.workouts.removeAll { known.ids.contains($0.id) || ($0.importID.map(known.importIDs.contains) ?? false) }
            added.routines.removeAll { routineIDs.contains($0.id) }
            added.customExercises.removeAll { customIDs.contains($0.exerciseID) }
            added.exercisePreferences.removeAll { preferenceIDs.contains($0.exerciseID) }
            // Only with the workout itself: for one already here, the user may have undone the adjustment
            // since, and putting it back would bring back sets they have deleted.
            let newIDs = Set(added.workouts.map(\.id))
            let adjustedIDs = Set(try context.fetch(FetchDescriptor<WorkoutAdjustment>()).map(\.workoutID))
            added.workoutAdjustments.removeAll { !newIDs.contains($0.workoutID) || adjustedIDs.contains($0.workoutID) }
            let reviewed = Dictionary(
                try context.fetch(FetchDescriptor<PlanReview>()).map { ($0.planID, $0.reviewedAt) },
                uniquingKeysWith: max)
            added.planReviews.removeAll { $0.reviewedAt <= reviewed[$0.planID] ?? .distantPast }
            let chosenIDs = Set(try context.fetch(FetchDescriptor<RoutineGoal>()).map(\.routineID))
            added.routineGoals.removeAll { chosenIDs.contains($0.routineID) }
            // Only with the routine itself: for one already here, they may be used up or taken back.
            let newSetIDs = Set(added.routines.flatMap(\.exercises).flatMap(\.sets).map(\.id))
            added.routineSetStarts.removeAll { !newSetIDs.contains($0.setID) }
            added = added.repaired(allowsActive: unfinished.isEmpty)
            result.knownWorkouts = backup.workouts.count - added.workouts.count
        }
        added.settleDates(keeping: replaced, stamping: stampsDates)

        added.workouts.forEach { $0.insert(into: context) }
        added.routines.forEach { $0.insert(into: context) }
        added.customExercises.forEach { $0.insert(into: context) }
        added.exercisePreferences.forEach { $0.insert(into: context) }
        added.plans.forEach { $0.insert(into: context) }
        added.avoidedExercises.forEach { $0.insert(into: context) }
        added.steadinessAnswers.forEach { $0.insert(into: context) }
        added.workoutAdjustments.forEach { $0.insert(into: context) }
        added.planReviews.forEach { $0.insert(into: context) }
        added.routineGoals.forEach { $0.insert(into: context) }
        added.routineSetStarts.forEach { $0.insert(into: context) }
        try beforeSave()
        try context.save()

        result.addedWorkouts = added.workouts.count
        result.addedRoutines = added.routines.count
        result.addedExercises = added.customExercises.count
        result.activeWorkoutID = added.workouts.first { $0.endedAt == nil }?.id
        return result
    }

    /// Marks everything for deletion. A bulk delete would skip the single save that makes replacing safe.
    private func deleteEverything(in context: ModelContext) throws {
        try context.fetch(FetchDescriptor<Workout>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<Routine>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<CustomExercise>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<ExercisePreference>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<TrainingPlan>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<AvoidedExercise>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<SteadinessAnswer>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<WorkoutAdjustment>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<PlanReview>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<RoutineGoal>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<RoutineSetStart>()).forEach(context.delete)
    }

    private struct KnownWorkouts {
        struct Times: Hashable {
            /// Whole seconds, because some files leave out the fraction.
            let start, end: Double
            init(_ start: Date, _ end: Date) {
                self.start = start.timeIntervalSince1970.rounded(.down)
                self.end = end.timeIntervalSince1970.rounded(.down)
            }
        }

        var ids: Set<UUID> = []
        var importIDs: Set<String> = []
        var times: Set<Times> = []

        init(_ context: ModelContext) throws {
            for workout in try context.fetch(FetchDescriptor<Workout>()) {
                ids.insert(workout.id)
                if let id = workout.importID { importIDs.insert(id) }
                if let end = workout.endedAt { times.insert(Times(workout.startedAt, end)) }
            }
        }

        /// The times catch the same history arriving another way, such as an old Iron file without IDs.
        func contains(_ workout: ImportedWorkout) -> Bool {
            importIDs.contains(workout.importID) || times.contains(Times(workout.startedAt, workout.endedAt))
        }
    }

    // MARK: Importing

    public func plan(_ history: ImportedHistory) throws -> ImportPlan {
        try plan(history, in: makeContext())
    }

    private func plan(_ history: ImportedHistory, in context: ModelContext) throws -> ImportPlan {
        let known = try KnownWorkouts(context)
        let routineIDs = Set(try context.fetch(FetchDescriptor<Routine>()).map(\.id))
        let custom = try context.fetch(FetchDescriptor<CustomExercise>()).map(ExerciseDefinition.init)
        let matcher = ExerciseMatcher(catalog: catalog, custom: custom)

        var plan = ImportPlan()
        plan.newWorkouts = history.workouts.filter { !known.contains($0) }
        plan.newRoutines = history.routines.filter { !routineIDs.contains($0.id) }
        plan.knownWorkouts = history.workouts.count - plan.newWorkouts.count
        plan.knownRoutines = history.routines.count - plan.newRoutines.count
        let entries = plan.newWorkouts.flatMap(\.entries) + plan.newRoutines.flatMap(\.entries)
        let needed = Set(entries.map(\.exerciseKey))
        let used = Set((history.workouts.flatMap(\.entries) + history.routines.flatMap(\.entries)).map(\.exerciseKey))
        for exercise in history.exercises {
            let match = matcher.match(exercise)
            // An exercise that only known workouts use was dealt with when those were imported.
            let isUnused = exercise.isUserDefined && !used.contains(exercise.id)
            guard needed.contains(exercise.id) || (isUnused && match == nil) else { continue }
            plan.exercises.append(exercise)
            plan.choices[exercise.id] = match.map(ExerciseChoice.existing) ?? .new
        }
        return plan
    }

    /// Adds everything that is not in Chalk yet.
    /// - Parameter choices: The user's corrections. Exercises left out use the suggested match.
    public func add(_ history: ImportedHistory, choices: [String: ExerciseChoice] = [:]) throws -> RestoreResult {
        let context = makeContext()
        // Worked out again, because something may have been saved since the preview.
        let plan = try plan(history, in: context)
        var result = RestoreResult(knownWorkouts: plan.knownWorkouts)

        let custom = try context.fetch(FetchDescriptor<CustomExercise>()).map(ExerciseDefinition.init)
        let customByID = Dictionary(custom.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var targets: [String: ExerciseDefinition] = [:]
        var createdByName: [String: ExerciseDefinition] = [:]
        for exercise in plan.exercises {
            switch choices[exercise.id] ?? plan.choices[exercise.id] ?? .new {
            case .existing(let definition):
                targets[exercise.id] = definition
            case .new:
                if let imported = customByID[exercise.customID] {
                    targets[exercise.id] = imported
                    continue
                }
                // One name gives one exercise, even if the other app had it under several IDs.
                let name = exercise.name.lowercased()
                if let created = createdByName[name], !exercise.isUserDefined {
                    targets[exercise.id] = created
                    continue
                }
                let custom = CustomExercise(name: exercise.name)
                custom.exerciseID = exercise.customID
                custom.instructions = exercise.instructions
                custom.primaryMusclesRaw = exercise.primaryMuscles.map(\.rawValue)
                custom.secondaryMusclesRaw = exercise.secondaryMuscles.map(\.rawValue)
                custom.equipmentRaw = exercise.equipment.rawValue
                custom.trackingRaw = exercise.tracking.rawValue
                context.insert(custom)
                let definition = ExerciseDefinition(custom)
                targets[exercise.id] = definition
                createdByName[name] = definition
                result.addedExercises += 1
            }
        }

        for workout in plan.newWorkouts {
            let model = Workout(title: workout.title, startedAt: workout.startedAt, endedAt: workout.endedAt)
            model.notes = workout.notes
            model.importID = workout.importID
            model.routineID = workout.routineID
            context.insert(model)
            model.exercises = workout.entries.enumerated().map { index, entry in
                let target = targets[entry.exerciseKey]
                let exercise = WorkoutExercise(
                    exerciseID: target?.id ?? entry.exerciseKey, exerciseName: target?.name ?? entry.exerciseKey, sortIndex: index)
                exercise.notes = entry.notes
                exercise.supersetID = entry.supersetID
                exercise.sets = entry.sets.enumerated().map { index, values in
                    let set = WorkoutSet(
                        sortIndex: index, kind: values.kind,
                        weightKilograms: Self.weight(values.weightKilograms, for: target), reps: values.reps,
                        durationSeconds: values.durationSeconds, distanceMeters: values.distanceMeters,
                        completedAt: workout.endedAt)
                    set.targetRepsLower = values.targetRepsLower
                    set.targetRepsUpper = values.targetRepsUpper
                    set.rpe = values.rpe
                    return set
                }
                return exercise
            }
        }

        let routines = FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex, order: .reverse)])
        let firstIndex = (try context.fetch(routines).first?.sortIndex ?? -1) + 1
        for (offset, routine) in plan.newRoutines.enumerated() {
            let model = Routine(name: routine.name, sortIndex: firstIndex + offset)
            model.id = routine.id
            model.notes = routine.notes
            context.insert(model)
            model.exercises = routine.entries.enumerated().map { index, entry in
                let target = targets[entry.exerciseKey]
                let exercise = RoutineExercise(
                    exerciseID: target?.id ?? entry.exerciseKey, exerciseName: target?.name ?? entry.exerciseKey, sortIndex: index)
                exercise.notes = entry.notes
                exercise.sets = entry.sets.enumerated().map { index, values in
                    RoutineSet(
                        sortIndex: index, kind: values.kind, weightKilograms: Self.weight(values.weightKilograms, for: target),
                        targetRepsLower: values.targetRepsLower, targetRepsUpper: values.targetRepsUpper)
                }
                return exercise
            }
        }

        try beforeSave()
        try context.save()
        result.addedWorkouts = plan.newWorkouts.count
        result.addedRoutines = plan.newRoutines.count
        return result
    }

    /// Other apps store zero when no weight was added to a bodyweight exercise.
    private static func weight(_ kilograms: Double?, for exercise: ExerciseDefinition?) -> Double? {
        kilograms == 0 && exercise?.tracking != .weightAndReps ? nil : kilograms
    }
}
