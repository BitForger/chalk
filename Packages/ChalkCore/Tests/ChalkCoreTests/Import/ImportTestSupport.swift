import Foundation
import SwiftData
@testable import ChalkCore

/// A store in memory, its safety copies in a temporary folder.
struct TestStore {
    let container: ModelContainer
    let folder: URL
    let transfer: TransferStore
    var safetyCopies: SafetyCopies { SafetyCopies(folder: folder) }

    init() throws {
        container = try ChalkStore.inMemory()
        folder = FileManager.default.temporaryDirectory.appending(path: "chalk-tests-\(UUID())", directoryHint: .isDirectory)
        transfer = TransferStore(container: container, safetyCopies: SafetyCopies(folder: folder))
    }

    /// Fills every field of every model, and adds a second of each with every optional left out.
    func fillEveryField() throws {
        let context = ModelContext(container)
        try Self.fillVersion1Fields(context)
        let plan = TrainingPlan(name: "Full body", sortIndex: 2)
        plan.createdAt = Date(timeIntervalSinceReferenceDate: 2.5)
        plan.routineIDs = [UUID(), UUID()]
        plan.request = PlanRequest()
        plan.sharedID = UUID()
        context.insert(plan)
        context.insert(TrainingPlan(name: ""))
        context.insert(AvoidedExercise(exerciseID: "Plank"))
        context.insert(AvoidedExercise(exerciseID: "Pullups"))
        context.insert(SteadinessAnswer(workoutExerciseID: UUID(), isSteady: true))
        context.insert(SteadinessAnswer(workoutExerciseID: UUID(), isSteady: false))
        let adjustment = WorkoutAdjustment(
            workoutID: UUID(), isLighter: true, minutes: 30, createdAt: Date(timeIntervalSinceReferenceDate: 3.5))
        adjustment.wasShortened = true
        adjustment.removedData = Data("removed".utf8)
        context.insert(adjustment)
        context.insert(WorkoutAdjustment(workoutID: UUID()))
        let review = PlanReview(planID: plan.id, reviewedAt: Date(timeIntervalSinceReferenceDate: 4.5))
        review.planChangedAt = Date(timeIntervalSinceReferenceDate: 3.5)
        context.insert(review)
        context.insert(PlanReview(planID: UUID()))
        context.insert(RoutineGoal(
            routineID: UUID(), goal: .getStronger, chosenAt: Date(timeIntervalSinceReferenceDate: 5.5)))
        context.insert(RoutineSetStart(
            setID: UUID(), reps: 8, weightKilograms: 86.18, chosenAt: Date(timeIntervalSinceReferenceDate: 6.5)))
        try context.save()
    }

    /// The same for the models that version 1 of the store already had.
    static func fillVersion1Fields(_ context: ModelContext) throws {
        let workout = Workout(title: "Push “A”, heavy", startedAt: Date(timeIntervalSinceReferenceDate: 700_000_000.123456))
        workout.endedAt = Date(timeIntervalSinceReferenceDate: 700_003_600.1)
        workout.notes = "Line one\nLine two 💪"
        workout.routineID = UUID()
        workout.importID = "strong:2024-01-01T10:00:00"
        workout.healthKitID = UUID()
        workout.healthRecorder = .watch
        context.insert(workout)
        let exercise = WorkoutExercise(exerciseID: "Barbell_Squat", exerciseName: "Barbell Squat", sortIndex: 3)
        exercise.supersetID = UUID()
        exercise.notes = "Belt"
        exercise.workout = workout
        let set = WorkoutSet(
            sortIndex: 2, kind: .drop, weightKilograms: 102.05828325, reps: 5, durationSeconds: 33.3,
            distanceMeters: 1609.344, completedAt: Date(timeIntervalSinceReferenceDate: 700_000_100.987654321))
        set.targetRepsLower = 4
        set.targetRepsUpper = 6
        set.rpe = 8.5
        set.exercise = exercise
        WorkoutSet().exercise = exercise
        let bare = WorkoutExercise(exerciseID: "gone", exerciseName: "Gone")
        bare.workout = workout
        context.insert(Workout(startedAt: Date(timeIntervalSinceReferenceDate: 600_000_000)))

        let routine = Routine(name: "Legs", sortIndex: 7)
        routine.notes = "Slowly"
        routine.createdAt = Date(timeIntervalSinceReferenceDate: 1.5)
        context.insert(routine)
        let planned = RoutineExercise(exerciseID: "Plank", exerciseName: "Plank", sortIndex: 1)
        planned.supersetID = UUID()
        planned.notes = "Tight"
        planned.routine = routine
        let target = RoutineSet(sortIndex: 1, kind: .warmUp, weightKilograms: 0.1, targetRepsLower: 1, targetRepsUpper: 2)
        target.durationSeconds = 60
        target.distanceMeters = 5
        target.exercise = planned
        RoutineSet().exercise = planned
        context.insert(Routine(name: ""))

        let custom = CustomExercise(name: "Sled Push")
        custom.instructions = "Push"
        custom.primaryMusclesRaw = ["quadriceps", "from the future"]
        custom.secondaryMusclesRaw = ["glutes"]
        custom.equipmentRaw = "machine"
        custom.trackingRaw = "duration"
        context.insert(custom)
        let preference = ExercisePreference(exerciseID: "Plank")
        preference.isFavorite = true
        preference.isHidden = true
        preference.restSeconds = 95.5
        preference.note = "Elbows"
        context.insert(preference)
        context.insert(ExercisePreference(exerciseID: "Pullups"))
        try context.save()
    }

    @discardableResult
    func addWorkout(_ title: String, start: Date = Date(timeIntervalSinceReferenceDate: 500_000_000), finished: Bool = true) throws -> UUID {
        let context = ModelContext(container)
        let workout = Workout(title: title, startedAt: start, endedAt: finished ? start + 60 : nil)
        context.insert(workout)
        let exercise = WorkoutExercise(exerciseID: "Barbell_Squat", exerciseName: "Barbell Squat")
        exercise.workout = workout
        WorkoutSet(weightKilograms: 100, reps: 5, completedAt: start + 30).exercise = exercise
        try context.save()
        return workout.id
    }

    func workouts() throws -> [Workout] {
        try ModelContext(container).fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
    }

    func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }
}

/// Fixed so tests give the same result everywhere.
let testZone = TimeZone(identifier: "Europe/Berlin")!

func history(_ text: String, weight: WeightUnit? = nil, distance: DistanceUnit? = nil) throws -> ImportedHistory {
    try history(Data(text.utf8), weight: weight, distance: distance)
}

func history(_ data: Data, weight: WeightUnit? = nil, distance: DistanceUnit? = nil) throws -> ImportedHistory {
    let file = try TransferFile.read(
        data, weightUnit: weight, distanceUnit: distance, timeZone: testZone, locale: Locale(identifier: "en_US"))
    guard case .history(let history) = file else { throw TransferError.unknownFile }
    return history
}
