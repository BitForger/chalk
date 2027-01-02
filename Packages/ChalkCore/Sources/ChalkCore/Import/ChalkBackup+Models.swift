import Foundation
import SwiftData

// Copies between stored models and backup records. A test fails if a stored field is missing here.

extension ChalkBackup {
    /// Everything in the store.
    init(context: ModelContext, createdAt: Date) throws {
        var workouts = FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])
        workouts.relationshipKeyPathsForPrefetching = [\.exercises]
        self.createdAt = createdAt
        // Kept alive while the records are made, so that sets are read in one go and not one exercise at a time, and
        // are loaded should another context delete them (see `WasDeleted.swift`).
        let loaded = try (context.fetch(FetchDescriptor<WorkoutSet>()), context.fetch(FetchDescriptor<WorkoutExercise>()))
        self.workouts = try withExtendedLifetime(loaded) { try context.fetch(workouts).map(WorkoutRecord.init) }
        let targets = try (context.fetch(FetchDescriptor<RoutineSet>()), context.fetch(FetchDescriptor<RoutineExercise>()))
        routines = try withExtendedLifetime(targets) {
            try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))
                .map(RoutineRecord.init)
        }
        customExercises = try context.fetch(FetchDescriptor<CustomExercise>(sortBy: [SortDescriptor(\.createdAt)]))
            .map(CustomExerciseRecord.init)
        exercisePreferences = try context.fetch(FetchDescriptor<ExercisePreference>(sortBy: [SortDescriptor(\.exerciseID)]))
            .map(PreferenceRecord.init)
        plans = try context.fetch(FetchDescriptor<TrainingPlan>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))
            .map(PlanRecord.init)
    }
}

extension ChalkBackup.WorkoutRecord {
    init(_ workout: Workout) {
        id = workout.id
        title = workout.title
        notes = workout.notes
        startedAt = workout.startedAt
        endedAt = workout.endedAt
        routineID = workout.routineID
        importID = workout.importID
        healthKitID = workout.healthKitID
        healthRecorderRaw = workout.healthRecorderRaw
        isLighter = workout.isLighter
        timeLimitMinutes = workout.timeLimitMinutes
        wasShortened = workout.wasShortened
        removedData = workout.removedData
        exercises = workout.orderedExercises.map(ChalkBackup.WorkoutExerciseRecord.init)
    }

    func insert(into context: ModelContext) {
        let workout = Workout(title: title, startedAt: startedAt, endedAt: endedAt)
        workout.id = id
        workout.notes = notes
        workout.routineID = routineID
        workout.importID = importID
        workout.healthKitID = healthKitID
        workout.healthRecorderRaw = healthRecorderRaw
        workout.isLighter = isLighter ?? false
        workout.timeLimitMinutes = timeLimitMinutes
        workout.wasShortened = wasShortened ?? false
        workout.removedData = removedData
        context.insert(workout)
        workout.exercises = exercises.map { $0.model() }
    }
}

extension ChalkBackup.WorkoutExerciseRecord {
    init(_ exercise: WorkoutExercise) {
        id = exercise.id
        exerciseID = exercise.exerciseID
        exerciseName = exercise.exerciseName
        sortIndex = exercise.sortIndex
        supersetID = exercise.supersetID
        notes = exercise.notes
        isSteady = exercise.isSteady
        sets = exercise.orderedSets.map(ChalkBackup.WorkoutSetRecord.init)
    }

    func model() -> WorkoutExercise {
        let exercise = WorkoutExercise(exerciseID: exerciseID, exerciseName: exerciseName, sortIndex: sortIndex)
        exercise.isSteady = isSteady
        exercise.id = id
        exercise.supersetID = supersetID
        exercise.notes = notes
        exercise.sets = sets.map { $0.model() }
        return exercise
    }
}

extension ChalkBackup.WorkoutSetRecord {
    init(_ set: WorkoutSet) {
        id = set.id
        sortIndex = set.sortIndex
        kindRaw = set.kindRaw
        weightKilograms = set.weightKilograms
        reps = set.reps
        durationSeconds = set.durationSeconds
        distanceMeters = set.distanceMeters
        targetRepsLower = set.targetRepsLower
        targetRepsUpper = set.targetRepsUpper
        rpe = set.rpe
        completedAt = set.completedAt
    }

    func model() -> WorkoutSet {
        let set = WorkoutSet(
            sortIndex: sortIndex, weightKilograms: weightKilograms, reps: reps,
            durationSeconds: durationSeconds, distanceMeters: distanceMeters, completedAt: completedAt)
        set.id = id
        set.kindRaw = kindRaw
        set.targetRepsLower = targetRepsLower
        set.targetRepsUpper = targetRepsUpper
        set.rpe = rpe
        return set
    }
}

extension ChalkBackup.RoutineRecord {
    init(_ routine: Routine) {
        id = routine.id
        name = routine.name
        notes = routine.notes
        sortIndex = routine.sortIndex
        createdAt = routine.createdAt
        goalRaw = routine.goalRaw
        exercises = routine.orderedExercises.map(ChalkBackup.RoutineExerciseRecord.init)
    }

    func insert(into context: ModelContext) {
        let routine = Routine(name: name, sortIndex: sortIndex)
        routine.id = id
        routine.notes = notes
        routine.createdAt = createdAt
        routine.goalRaw = goalRaw
        context.insert(routine)
        routine.exercises = exercises.map { $0.model() }
    }
}

extension ChalkBackup.RoutineExerciseRecord {
    init(_ exercise: RoutineExercise) {
        id = exercise.id
        exerciseID = exercise.exerciseID
        exerciseName = exercise.exerciseName
        sortIndex = exercise.sortIndex
        supersetID = exercise.supersetID
        notes = exercise.notes
        sets = exercise.orderedSets.map(ChalkBackup.RoutineSetRecord.init)
    }

    func model() -> RoutineExercise {
        let exercise = RoutineExercise(exerciseID: exerciseID, exerciseName: exerciseName, sortIndex: sortIndex)
        exercise.id = id
        exercise.supersetID = supersetID
        exercise.notes = notes
        exercise.sets = sets.map { $0.model() }
        return exercise
    }
}

extension ChalkBackup.RoutineSetRecord {
    init(_ set: RoutineSet) {
        id = set.id
        sortIndex = set.sortIndex
        kindRaw = set.kindRaw
        weightKilograms = set.weightKilograms
        targetRepsLower = set.targetRepsLower
        targetRepsUpper = set.targetRepsUpper
        durationSeconds = set.durationSeconds
        distanceMeters = set.distanceMeters
        startReps = set.startReps
        startWeightKilograms = set.startWeightKilograms
        startChosenAt = set.startChosenAt
    }

    func model() -> RoutineSet {
        let set = RoutineSet(
            sortIndex: sortIndex, weightKilograms: weightKilograms,
            targetRepsLower: targetRepsLower, targetRepsUpper: targetRepsUpper)
        set.id = id
        set.kindRaw = kindRaw
        set.durationSeconds = durationSeconds
        set.distanceMeters = distanceMeters
        set.startReps = startReps
        set.startWeightKilograms = startWeightKilograms
        set.startChosenAt = startChosenAt
        return set
    }
}

extension ChalkBackup.CustomExerciseRecord {
    init(_ exercise: CustomExercise) {
        exerciseID = exercise.exerciseID
        name = exercise.name
        instructions = exercise.instructions
        primaryMusclesRaw = exercise.primaryMusclesRaw
        secondaryMusclesRaw = exercise.secondaryMusclesRaw
        equipmentRaw = exercise.equipmentRaw
        trackingRaw = exercise.trackingRaw
        createdAt = exercise.createdAt
    }

    func insert(into context: ModelContext) {
        let exercise = CustomExercise(name: name)
        exercise.exerciseID = exerciseID
        exercise.instructions = instructions
        exercise.primaryMusclesRaw = primaryMusclesRaw
        exercise.secondaryMusclesRaw = secondaryMusclesRaw
        exercise.equipmentRaw = equipmentRaw
        exercise.trackingRaw = trackingRaw
        exercise.createdAt = createdAt
        context.insert(exercise)
    }
}

extension ChalkBackup.PreferenceRecord {
    init(_ preference: ExercisePreference) {
        exerciseID = preference.exerciseID
        isFavorite = preference.isFavorite
        isHidden = preference.isHidden
        isAvoided = preference.isAvoided
        restSeconds = preference.restSeconds
        note = preference.note
        updatedAt = preference.updatedAt
    }

    func insert(into context: ModelContext) {
        let preference = ExercisePreference(exerciseID: exerciseID)
        preference.isFavorite = isFavorite
        preference.isHidden = isHidden
        preference.isAvoided = isAvoided ?? false
        preference.restSeconds = restSeconds
        preference.note = note
        preference.updatedAt = updatedAt
        context.insert(preference)
    }
}

extension ChalkBackup.PlanRecord {
    init(_ plan: TrainingPlan) {
        id = plan.id
        name = plan.name
        sortIndex = plan.sortIndex
        createdAt = plan.createdAt
        routineIDStrings = plan.routineIDStrings
        requestData = plan.requestData
        sharedID = plan.sharedID
        reviewedAt = plan.reviewedAt
        rewrittenAt = plan.rewrittenAt
    }

    func insert(into context: ModelContext) {
        let plan = TrainingPlan(name: name, sortIndex: sortIndex)
        plan.id = id
        plan.createdAt = createdAt
        plan.routineIDStrings = routineIDStrings
        plan.requestData = requestData
        plan.sharedID = sharedID
        plan.reviewedAt = reviewedAt
        plan.rewrittenAt = rewrittenAt
        context.insert(plan)
    }
}
