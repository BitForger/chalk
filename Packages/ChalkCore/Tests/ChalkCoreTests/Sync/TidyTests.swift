import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// Sync has no unique constraints, so a device can receive a second copy of what it has.
///
/// Why no item can vanish when two devices tidy at once, each with only some of the rows: a device deletes an item
/// only while it holds a copy with the same ID and a strictly earlier date. Every device compares the same dates,
/// to the millisecond iCloud keeps. So the earliest copy of all is never deleted by anyone, and a device that has
/// not received it yet deletes only copies later than the one it keeps. For workouts only copies that start in the
/// same second are compared: editing a start time moves a copy out of that group, and can at most save it.
@MainActor @Suite struct TidyTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let told = Told()
    /// A whole second, so that the offsets below are the only fractions.
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let id = UUID()

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
        store.add(observer: told)
    }

    private var stored: ModelContext { ModelContext(container) }

    private func date(_ milliseconds: Double) -> Date { now.addingTimeInterval(milliseconds / 1000) }

    private func names(_ context: ModelContext) throws -> [[String]] {
        [
            try context.all(Workout.self).map(\.title).sorted(), try context.all(Routine.self).map(\.name).sorted(),
            try context.all(TrainingPlan.self).map(\.name).sorted(),
            try context.all(CustomExercise.self).map(\.name).sorted(),
        ]
    }

    /// One of each kind with the shared ID, named `name` and dated `milliseconds` after `now`.
    private func insertEachKind(_ name: String, _ milliseconds: Double, into context: ModelContext) {
        insertWorkout(name, startedAt: date(milliseconds), endedAt: date(600_000), id: id, into: context)
        let routine = Routine(name: name)
        routine.id = id
        routine.createdAt = date(milliseconds)
        context.insert(routine)
        routine.append(RoutineExercise(exerciseID: "Plank", exerciseName: "Plank"))
        let plan = TrainingPlan(name: name)
        plan.id = id
        plan.createdAt = date(milliseconds)
        context.insert(plan)
        let custom = CustomExercise(name: name)
        custom.exerciseID = "custom.\(id)"
        custom.createdAt = date(milliseconds)
        context.insert(custom)
    }

    @Test func theEarliestOfEachKindStaysWithItsChildren() throws {
        try elsewhere(container) {
            insertEachKind("late", 3, into: $0)
            insertEachKind("early", 1, into: $0)
        }
        #expect(try store.tidy(now: now))
        #expect(try names(stored) == Array(repeating: ["early"], count: 4))
        #expect(try stored.all(WorkoutExercise.self).count == 1)
        #expect(try stored.all(WorkoutSet.self).count == 2)
        #expect(try stored.all(RoutineExercise.self).count == 1)
        #expect(try !store.tidy(now: now))
        #expect(told.events.isEmpty)
    }

    /// Both devices have the same rows, in whatever order they came.
    @Test func twoDevicesTidyingAloneKeepTheSameOne() throws {
        var kept: [[[String]]] = []
        for order in [[("a", 1.0), ("b", 4.0), ("c", 2.0)], [("c", 2.0), ("b", 4.0), ("a", 1.0)]] {
            let container = try ChalkStore.inMemory()
            try elsewhere(container) { context in
                for (name, offset) in order { insertEachKind(name, offset, into: context) }
            }
            try WorkoutSessionStore(context: container.mainContext).tidy(now: now)
            kept.append(try names(ModelContext(container)))
        }
        #expect(kept[0] == kept[1])
        #expect(kept[0] == Array(repeating: ["a"], count: 4))
    }

    /// A finer difference than a millisecond is lost on the way through iCloud.
    @Test(arguments: [0, 0.4])
    func equalDatesDeleteNothing(difference: Double) throws {
        try elsewhere(container) {
            insertEachKind("one", 2, into: $0)
            insertEachKind("two", 2 + difference, into: $0)
        }
        #expect(try !store.tidy(now: now))
        #expect(try names(stored) == Array(repeating: ["one", "two"], count: 4))
    }

    @Test func aStartTimeEditedOnOneCopyKeepsBoth() throws {
        try elsewhere(container) {
            insertWorkout("edited", startedAt: date(-3_600_000), endedAt: now, id: id, into: $0)
            insertWorkout("original", startedAt: date(2), endedAt: now, id: id, into: $0)
        }
        #expect(try !store.tidy(now: now))
        #expect(try stored.all(Workout.self).count == 2)
    }

    @Test func answersAdjustmentsAndReviewsStay() throws {
        try elsewhere(container) { context in
            insertEachKind("early", 1, into: context)
            insertEachKind("late", 3, into: context)
            for workout in try context.all(Workout.self) {
                // Copies of one workout have exercises with the same IDs.
                workout.orderedExercises[0].id = id
            }
            context.insert(SteadinessAnswer(workoutExerciseID: id, isSteady: true))
            context.insert(WorkoutAdjustment(workoutID: id))
            context.insert(PlanReview(planID: id))
        }
        try store.tidy(now: now)
        #expect(try stored.all(SteadinessAnswer.self).count == 1)
        #expect(try stored.all(WorkoutAdjustment.self).count == 1)
        #expect(try stored.all(PlanReview.self).count == 1)
    }

    /// Deleting the finished copy could leave only one that no screen shows.
    @Test(arguments: [0, 1])
    func aWorkoutWithAnUnfinishedCopyKeepsEveryCopy(ticked: Int) throws {
        try elsewhere(container) {
            insertWorkout("from backup", startedAt: date(1), id: id, ticked: ticked, into: $0)
            insertWorkout("finished", startedAt: date(3), endedAt: date(600_000), id: id, into: $0)
        }
        #expect(try !store.tidy(now: now.addingTimeInterval(200_000)))
        #expect(try stored.all(Workout.self).count == 2)
        #expect(try stored.all(Workout.self).count { $0.isActive } == 1)
    }

    @Test func thisDevicesActiveWorkoutIsNeitherDeletedNorEnded() throws {
        let workout = try store.startEmpty(title: "Mine", at: date(3))
        let exercise = try store.addExercise(ExerciseCatalog.bundled["Barbell_Squat"]!, to: workout)
        try store.setCompleted(true, exercise.orderedSets[0], at: date(5))
        try elsewhere(container) {
            insertWorkout("copy", startedAt: date(1), id: workout.id, into: $0)
        }
        #expect(try !store.tidy(now: now.addingTimeInterval(1_000_000)))
        #expect(store.active === workout)
        #expect(workout.isActive)
        #expect(try stored.all(Workout.self).count == 2)
    }

    /// Of a workout started at `now`, with its last set ticked a minute later.
    private func insertTheirs(ticked: Int = 1) throws {
        try elsewhere(container) { context in
            insertWorkout("theirs", startedAt: now, id: id, ticked: ticked, into: context)
            context.insert(WorkoutAdjustment(workoutID: id))
            try context.all(WorkoutAdjustment.self)[0].removedData = Data("sets".utf8)
        }
    }

    @Test(arguments: [(86_400.0 + 59, false), (86_400.0 + 61, true)])
    func anotherDevicesWorkoutIsEndedADayAfterItsLastSet(later: Double, isEnded: Bool) throws {
        let mine = try WorkoutSessionStore(context: container.mainContext, defaults: DeviceDefaults().defaults)
        try insertTheirs()
        #expect(try mine.tidy(now: now.addingTimeInterval(later)) == isEnded)
        let workout = try #require(try stored.all(Workout.self).first)
        #expect(workout.endedAt == (isEnded ? now.addingTimeInterval(60) : nil))
        #expect(try stored.all(WorkoutSet.self).count == 2)
        #expect(try stored.all(WorkoutAdjustment.self)[0].removedData == (isEnded ? nil : Data("sets".utf8)))
        #expect(told.events.isEmpty)
    }

    @Test func oneWithNothingTickedOffStays() throws {
        let device = DeviceDefaults()
        let mine = try WorkoutSessionStore(context: container.mainContext, defaults: device.defaults)
        try insertTheirs(ticked: 0)
        #expect(try !mine.tidy(now: now.addingTimeInterval(1_000_000)))
        #expect(try stored.all(Workout.self)[0].isActive)
    }

    // MARK: Rows that change while the session holds them

    /// This device's memory is empty, and another device's workout has been looked at once.
    private func heldTheirs() throws -> (WorkoutSessionStore, DeviceDefaults) {
        let device = DeviceDefaults()
        let mine = try WorkoutSessionStore(context: container.mainContext, defaults: device.defaults)
        try insertTheirs()
        #expect(try !mine.tidy(now: now.addingTimeInterval(120)))
        #expect(try container.mainContext.all(Workout.self)[0].completedSets.count == 1)
        return (mine, device)
    }

    @Test func aSetThatArrivedSinceKeepsTheWorkoutInProgress() throws {
        let (mine, _) = try heldTheirs()
        try elsewhere(container) { context in
            try context.all(WorkoutSet.self).first { !$0.isCompleted }?.completedAt = now.addingTimeInterval(3600)
        }
        #expect(try !mine.tidy(now: now.addingTimeInterval(86_400 + 120)))
        #expect(try mine.tidy(now: now.addingTimeInterval(86_400 + 3601)))
        #expect(try stored.all(Workout.self)[0].endedAt == now.addingTimeInterval(3600))
    }

    @Test func oneFinishedSinceKeepsItsEnd() throws {
        let (mine, _) = try heldTheirs()
        try elsewhere(container) { try $0.all(Workout.self)[0].endedAt = now.addingTimeInterval(900) }
        #expect(try !mine.tidy(now: now.addingTimeInterval(1_000_000)))
        #expect(try stored.all(Workout.self)[0].endedAt == now.addingTimeInterval(900))
    }

    @Test func oneDeletedSinceStaysDeleted() throws {
        let (mine, _) = try heldTheirs()
        try elsewhere(container) { context in try context.all(Workout.self).forEach(context.delete) }
        #expect(try !mine.tidy(now: now.addingTimeInterval(1_000_000)))
        #expect(try stored.all(Workout.self).isEmpty)
    }

    @Test func aHeldCopyThatTurnsOutToBeSurplusIsDeleted() throws {
        try elsewhere(container) { insertWorkout("late", startedAt: date(3), endedAt: now, id: id, into: $0) }
        let held = try #require(try container.mainContext.all(Workout.self).first)
        try elsewhere(container) { insertWorkout("early", startedAt: date(1), endedAt: now, id: id, into: $0) }
        #expect(try store.tidy(now: now))
        #expect(held.wasDeleted)
        #expect(try stored.all(Workout.self).map(\.title) == ["early"])
    }
}
