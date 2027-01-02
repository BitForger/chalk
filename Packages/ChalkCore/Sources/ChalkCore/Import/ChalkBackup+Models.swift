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
        avoidedExercises = try context.fetch(FetchDescriptor<AvoidedExercise>(
            sortBy: [SortDescriptor(\.exerciseID), SortDescriptor(\.createdAt)])).map(AvoidedRecord.init)
        steadinessAnswers = try context.fetch(FetchDescriptor<SteadinessAnswer>(sortBy: [SortDescriptor(\.answeredAt)]))
            .map(SteadinessRecord.init)
        workoutAdjustments = try context.fetch(FetchDescriptor<WorkoutAdjustment>(sortBy: [SortDescriptor(\.createdAt)]))
            .map(AdjustmentRecord.init)
        planReviews = try context.fetch(FetchDescriptor<PlanReview>(sortBy: [SortDescriptor(\.reviewedAt)]))
            .map(ReviewRecord.init)
        routineGoals = try context.fetch(FetchDescriptor<RoutineGoal>(sortBy: [SortDescriptor(\.chosenAt)]))
            .map(GoalRecord.init)
        routineSetStarts = try context.fetch(FetchDescriptor<RoutineSetStart>(sortBy: [SortDescriptor(\.chosenAt)]))
            .map(SetStartRecord.init)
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
        sets = exercise.orderedSets.map(ChalkBackup.WorkoutSetRecord.init)
    }

    func model() -> WorkoutExercise {
        let exercise = WorkoutExercise(exerciseID: exerciseID, exerciseName: exerciseName, sortIndex: sortIndex)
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
        exercises = routine.orderedExercises.map(ChalkBackup.RoutineExerciseRecord.init)
    }

    func insert(into context: ModelContext) {
        let routine = Routine(name: name, sortIndex: sortIndex)
        routine.id = id
        routine.notes = notes
        routine.createdAt = createdAt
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
    }

    func model() -> RoutineSet {
        let set = RoutineSet(
            sortIndex: sortIndex, weightKilograms: weightKilograms,
            targetRepsLower: targetRepsLower, targetRepsUpper: targetRepsUpper)
        set.id = id
        set.kindRaw = kindRaw
        set.durationSeconds = durationSeconds
        set.distanceMeters = distanceMeters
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
        restSeconds = preference.restSeconds
        note = preference.note
        updatedAt = preference.updatedAt
    }

    func insert(into context: ModelContext) {
        let preference = ExercisePreference(exerciseID: exerciseID)
        preference.isFavorite = isFavorite
        preference.isHidden = isHidden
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
    }

    func insert(into context: ModelContext) {
        let plan = TrainingPlan(name: name, sortIndex: sortIndex)
        plan.id = id
        plan.createdAt = createdAt
        plan.routineIDStrings = routineIDStrings
        plan.requestData = requestData
        plan.sharedID = sharedID
        context.insert(plan)
    }
}

extension ChalkBackup.AvoidedRecord {
    init(_ avoided: AvoidedExercise) {
        exerciseID = avoided.exerciseID
        createdAt = avoided.createdAt
    }

    func insert(into context: ModelContext) {
        let avoided = AvoidedExercise(exerciseID: exerciseID)
        avoided.createdAt = createdAt
        context.insert(avoided)
    }
}

extension ChalkBackup.SteadinessRecord {
    init(_ answer: SteadinessAnswer) {
        workoutExerciseID = answer.workoutExerciseID
        isSteady = answer.isSteady
        answeredAt = answer.answeredAt
    }

    func insert(into context: ModelContext) {
        context.insert(SteadinessAnswer(workoutExerciseID: workoutExerciseID, isSteady: isSteady, answeredAt: answeredAt))
    }
}

extension ChalkBackup.AdjustmentRecord {
    init(_ adjustment: WorkoutAdjustment) {
        workoutID = adjustment.workoutID
        isLighter = adjustment.isLighter
        minutes = adjustment.minutes
        wasShortened = adjustment.wasShortened
        removedData = adjustment.removedData
        createdAt = adjustment.createdAt
    }

    func insert(into context: ModelContext) {
        let adjustment = WorkoutAdjustment(
            workoutID: workoutID, isLighter: isLighter, minutes: minutes, createdAt: createdAt)
        adjustment.wasShortened = wasShortened
        adjustment.removedData = removedData
        context.insert(adjustment)
    }
}

extension ChalkBackup.ReviewRecord {
    init(_ review: PlanReview) {
        planID = review.planID
        reviewedAt = review.reviewedAt
        planChangedAt = review.planChangedAt
    }

    func insert(into context: ModelContext) {
        let review = PlanReview(planID: planID, reviewedAt: reviewedAt)
        review.planChangedAt = planChangedAt
        context.insert(review)
    }
}

extension ChalkBackup.SetStartRecord {
    init(_ start: RoutineSetStart) {
        setID = start.setID
        reps = start.reps
        weightKilograms = start.weightKilograms
        chosenAt = start.chosenAt
    }

    func insert(into context: ModelContext) {
        context.insert(RoutineSetStart(setID: setID, reps: reps, weightKilograms: weightKilograms, chosenAt: chosenAt))
    }
}

extension ChalkBackup.GoalRecord {
    init(_ goal: RoutineGoal) {
        routineID = goal.routineID
        goalRaw = goal.goalRaw
        chosenAt = goal.chosenAt
    }

    func insert(into context: ModelContext) {
        // The raw value is kept, in case it is from a newer version.
        let goal = RoutineGoal(routineID: routineID, goal: .generalFitness, chosenAt: chosenAt)
        goal.goalRaw = goalRaw
        context.insert(goal)
    }
}
