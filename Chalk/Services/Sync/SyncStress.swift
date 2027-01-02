#if DEBUG
import ChalkCore
import Foundation
import SwiftData

/// What `SyncSample` does to the store. Off the main thread and with a context of its own, as a download is.
nonisolated enum SyncStress {
    /// The routines are gone and the workouts renamed, for the UI test.
    @concurrent
    static func deleteRoutines(in container: ModelContainer) async throws {
        let context = ModelContext(container)
        try context.fetch(FetchDescriptor<Routine>()).forEach(context.delete)
        for workout in try context.fetch(FetchDescriptor<Workout>()) { workout.title = "Changed on Another Device" }
        try context.save()
    }

    /// As when the user signs out of iCloud. `batched` removes each type at once, which saves no context and only a
    /// store on disk can do.
    @concurrent
    static func deleteEverything(in container: ModelContainer, batched: Bool) async throws {
        print("SyncStress: everything\(batched ? " in batches" : "")")
        let context = ModelContext(container)
        // Batches don't follow cascade rules, so the children go first.
        try delete(WorkoutSet.self, in: context, batched: batched)
        try delete(WorkoutExercise.self, in: context, batched: batched)
        try delete(Workout.self, in: context, batched: batched)
        try delete(RoutineSet.self, in: context, batched: batched)
        try delete(RoutineExercise.self, in: context, batched: batched)
        try delete(Routine.self, in: context, batched: batched)
        try delete(TrainingPlan.self, in: context, batched: batched)
        try delete(CustomExercise.self, in: context, batched: batched)
        try delete(ExercisePreference.self, in: context, batched: batched)
        try delete(AvoidedExercise.self, in: context, batched: batched)
        try delete(PlanReview.self, in: context, batched: batched)
        try delete(SteadinessAnswer.self, in: context, batched: batched)
        try delete(WorkoutAdjustment.self, in: context, batched: batched)
        try delete(RoutineGoal.self, in: context, batched: batched)
        try delete(RoutineSetStart.self, in: context, batched: batched)
        try context.save()
    }

    private static func delete<Model: PersistentModel>(
        _ type: Model.Type, in context: ModelContext, batched: Bool = false
    ) throws {
        if batched { return try context.delete(model: type) }
        try context.fetch(FetchDescriptor<Model>()).forEach(context.delete)
    }

    /// The store fills again, as after signing in.
    @MainActor
    static func fill(_ container: ModelContainer) throws {
        let context = ModelContext(container)
        try SampleData.fillForStore(context)
        try SampleData.fillPlan(context)
        for name in ["Cable Twist", "Sled Push"] { context.insert(CustomExercise(name: name)) }
        try context.save()
    }

    /// One change to one item. The newest and first ones are picked more often, because screens show them.
    @concurrent
    static func change(_ container: ModelContainer) async throws {
        let context = ModelContext(container)
        switch Int.random(in: 0..<12) {
        case 0...3: try changeWorkout(in: context)
        case 4...6: try changeRoutine(in: context)
        case 7: try changePlan(in: context)
        case 8: try changeCustomExercise(in: context)
        case 9: try changePreference(in: context)
        case 10: try changeReview(in: context)
        default: try changeRunningWorkout(in: context)
        }
        try context.save()
    }

    private enum Change: CaseIterable { case delete, edit, add }

    private static func pick<Element>(_ elements: [Element]) -> Element? {
        guard !elements.isEmpty else { return nil }
        return elements[Int.random(in: 0..<(Bool.random() ? min(3, elements.count) : elements.count))]
    }

    private static func note(_ what: String) {
        print("SyncStress: \(what)")
    }

    private static func changeWorkout(in context: ModelContext) throws {
        let finished = try context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))
        let change = Change.allCases.randomElement()!
        guard let workout = pick(finished), Int.random(in: 0..<6) > 0 else {
            let start = Date.now.addingTimeInterval(-Double.random(in: 0...400_000))
            let workout = Workout(title: "Added Elsewhere", startedAt: start, endedAt: start.addingTimeInterval(1800))
            context.insert(workout)
            add(exerciseTo: workout, at: 0)
            note("add workout")
            return
        }
        let exercise = pick(workout.orderedExercises)
        switch Int.random(in: 0..<3) {
        case 0:
            note("\(change) workout \(workout.title)")
            switch change {
            case .delete: context.delete(workout)
            case .edit:
                workout.title = "Renamed \(Int.random(in: 0..<100))"
                workout.notes = Bool.random() ? "" : "Notes from elsewhere"
            case .add: add(exerciseTo: workout, at: workout.orderedExercises.count)
            }
        case 1:
            guard let exercise else { return }
            note("\(change) exercise \(exercise.exerciseName)")
            switch change {
            case .delete: context.delete(exercise)
            case .edit: exercise.notes = "Edited \(Int.random(in: 0..<100))"
            case .add: add(setTo: exercise)
            }
        default:
            guard let exercise, let set = pick(exercise.orderedSets) else { return }
            note("\(change) set of \(exercise.exerciseName)")
            switch change {
            case .delete: context.delete(set)
            case .edit:
                set.weightKilograms = Double(Int.random(in: 1...200))
                set.reps = Int.random(in: 1...15)
            case .add: add(setTo: exercise)
            }
        }
    }

    private static func add(exerciseTo workout: Workout, at index: Int) {
        let exercise = WorkoutExercise(exerciseID: "Barbell_Squat", exerciseName: "Barbell Squat", sortIndex: index)
        workout.append(exercise)
        add(setTo: exercise)
    }

    private static func add(setTo exercise: WorkoutExercise) {
        exercise.append(WorkoutSet(
            sortIndex: exercise.orderedSets.count, weightKilograms: 60, reps: 5,
            completedAt: (exercise.workout?.startedAt ?? .now).addingTimeInterval(60)))
    }

    /// Another device leaves the workout in progress here alone, except that it can delete parts of it.
    private static func changeRunningWorkout(in context: ModelContext) throws {
        let running = try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil }))
        guard let workout = running.first, let exercise = pick(workout.orderedExercises) else { return }
        switch Int.random(in: 0..<8) {
        case 0:
            note("delete running workout")
            context.delete(workout)
        case 1:
            note("delete running exercise")
            context.delete(exercise)
        case 2...4:
            guard let set = pick(exercise.orderedSets) else { return }
            note("delete running set")
            context.delete(set)
        default:
            guard let set = pick(exercise.orderedSets) else { return }
            note("edit running set")
            set.weightKilograms = Double(Int.random(in: 1...200))
        }
    }

    private static func changeRoutine(in context: ModelContext) throws {
        let routines = try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex)]))
        let change = Change.allCases.randomElement()!
        guard let routine = pick(routines), routines.count > 2 || Int.random(in: 0..<3) > 0 else {
            let routine = Routine(name: "Routine \(Int.random(in: 0..<100))", sortIndex: routines.count)
            context.insert(routine)
            add(exerciseTo: routine)
            note("add routine")
            return
        }
        let exercise = pick(routine.orderedExercises)
        switch Int.random(in: 0..<3) {
        case 0:
            note("\(change) routine \(routine.name)")
            switch change {
            case .delete: context.delete(routine)
            case .edit: routine.name = "Routine \(Int.random(in: 0..<100))"
            case .add: add(exerciseTo: routine)
            }
        case 1:
            guard let exercise else { return add(exerciseTo: routine) }
            note("\(change) routine exercise \(exercise.exerciseName)")
            switch change {
            case .delete: context.delete(exercise)
            case .edit: exercise.notes = "Edited \(Int.random(in: 0..<100))"
            case .add:
                exercise.append(RoutineSet(sortIndex: exercise.orderedSets.count, targetRepsLower: 5, targetRepsUpper: 8))
            }
        default:
            guard let set = pick(exercise?.orderedSets ?? []) else { return }
            note("\(change) routine set")
            switch change {
            case .delete: context.delete(set)
            case .edit, .add: set.weightKilograms = Double(Int.random(in: 1...200))
            }
        }
    }

    private static func add(exerciseTo routine: Routine) {
        let exercise = RoutineExercise(
            exerciseID: "Barbell_Deadlift", exerciseName: "Barbell Deadlift", sortIndex: routine.orderedExercises.count)
        routine.append(exercise)
        exercise.append(RoutineSet(sortIndex: 0, targetRepsLower: 5, targetRepsUpper: 5))
    }

    private static func changePlan(in context: ModelContext) throws {
        let plans = try context.fetch(FetchDescriptor<TrainingPlan>())
        let change = Change.allCases.randomElement()!
        guard let plan = pick(plans) else {
            let plan = TrainingPlan(name: "Plan from Elsewhere")
            plan.routineIDs = try context.fetch(FetchDescriptor<Routine>()).suffix(2).map(\.id)
            context.insert(plan)
            note("add plan")
            return
        }
        note("\(change) plan")
        switch change {
        case .delete: context.delete(plan)
        case .edit: plan.name = "Plan \(Int.random(in: 0..<100))"
        case .add: plan.routineIDs = Array(plan.routineIDs.shuffled().dropLast())
        }
    }

    private static func changeCustomExercise(in context: ModelContext) throws {
        let exercises = try context.fetch(FetchDescriptor<CustomExercise>(sortBy: [SortDescriptor(\.createdAt)]))
        let change = Change.allCases.randomElement()!
        note("\(change) custom exercise")
        guard let exercise = pick(exercises), change != .add else {
            let exercise = CustomExercise(name: "Custom \(Int.random(in: 0..<100))")
            context.insert(exercise)
            if let routine = try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.sortIndex)])).first {
                let entry = RoutineExercise(
                    exerciseID: exercise.exerciseID, exerciseName: exercise.name,
                    sortIndex: routine.orderedExercises.count)
                routine.append(entry)
            }
            return
        }
        if change == .delete { context.delete(exercise) } else { exercise.name = "Custom \(Int.random(in: 0..<100))" }
    }

    private static func changePreference(in context: ModelContext) throws {
        let preferences = try context.fetch(FetchDescriptor<ExercisePreference>())
        let avoided = try context.fetch(FetchDescriptor<AvoidedExercise>())
        let id = ["Barbell_Squat", "Barbell_Deadlift", "Pullups", "Barbell_Curl"].randomElement()!
        note("preference")
        switch Int.random(in: 0..<4) {
        case 0: preferences.forEach(context.delete)
        case 1:
            let preference = preferences.first { $0.exerciseID == id } ?? ExercisePreference(exerciseID: id)
            if preference.modelContext == nil { context.insert(preference) }
            preference.isFavorite = Bool.random()
            preference.note = "Note \(Int.random(in: 0..<100))"
            preference.updatedAt = .now
        case 2: context.insert(AvoidedExercise(exerciseID: id))
        default: avoided.forEach(context.delete)
        }
    }

    private static func changeReview(in context: ModelContext) throws {
        note("review")
        if Bool.random() {
            if let plan = try context.fetch(FetchDescriptor<TrainingPlan>()).first, Bool.random() {
                context.insert(PlanReview(planID: plan.id))
            }
            if let exercise = pick(try context.fetch(FetchDescriptor<WorkoutExercise>())) {
                context.insert(SteadinessAnswer(workoutExerciseID: exercise.id, isSteady: .random()))
            }
            if let workout = pick(try context.fetch(FetchDescriptor<Workout>())) {
                context.insert(WorkoutAdjustment(workoutID: workout.id, isLighter: .random(), minutes: 30))
            }
        } else {
            try delete(PlanReview.self, in: context)
            try delete(SteadinessAnswer.self, in: context)
            try delete(WorkoutAdjustment.self, in: context)
        }
    }
}
#endif
