import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct PlanReviewStoreTests {
    typealias Disk = PlanStoreTests.Disk

    private static let squat = "Barbell_Squat"
    private static let press = "Barbell_Bench_Press_-_Medium_Grip"
    private static let curl = "Barbell_Curl"

    let disk = Disk()
    let container: ModelContainer
    let session: WorkoutSessionStore
    let store: PlanStore
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
        store = PlanStore(context: container.mainContext, save: disk.save)
    }

    private func create(sets: Int = 3) throws -> TrainingPlan {
        let exercises = [Self.squat, Self.press, Self.curl].map {
            PlanProposal.Exercise(exerciseID: $0, sets: sets, repsLower: 6, repsUpper: 10)
        }
        return try store.create(PlanProposal(
            name: "Plan", request: PlanRequest(),
            days: [.init(name: "A", exercises: exercises), .init(name: "B", exercises: exercises)])
        ) { ExerciseCatalog.bundled[$0]?.name }
    }

    private func date(daysAgo: Int) -> Date { now.addingTimeInterval(-Double(daysAgo) * 86_400) }

    /// Does the first set of each exercise, or all of them, with these weights.
    @discardableResult
    private func train(
        _ plan: TrainingPlan, day: Int = 0, daysAgo: Int, weights: [String: Double] = [:], reps: Int = 8
    ) throws -> Workout {
        let routine = try store.routines(of: plan)[day]
        let workout = try session.start(routine, at: date(daysAgo: daysAgo))
        for exercise in workout.orderedExercises {
            for set in exercise.orderedSets {
                set.weightKilograms = weights[exercise.exerciseID] ?? 40
                set.reps = reps
                try session.setCompleted(true, set)
            }
        }
        return try session.finish(at: date(daysAgo: daysAgo).addingTimeInterval(1_800))
    }

    /// As stored, not what is only in memory.
    private func reviewed() throws -> Date? { try storedPlan(in: ModelContext(container)).reviewedAt }
    private func rewritten() throws -> Date? { try storedPlan(in: ModelContext(container)).rewrittenAt }

    private func definition(_ id: String) -> ExerciseDefinition? { ExerciseCatalog.bundled[id] }

    @Test func milestoneCountsThePlansFinishedWorkouts() throws {
        let plan = try create()
        #expect(try store.milestone(of: plan, now: now).workouts == 0)
        for index in 0..<10 { try train(plan, day: index % 2, daysAgo: 60 - index * 6) }
        // Not from the plan.
        try session.startEmpty(at: date(daysAgo: 1))
        try session.addExercise(ExerciseCatalog.bundled[Self.squat]!, to: session.active!)
        try session.setCompleted(true, session.active!.orderedExercises[0].orderedSets[0])
        try session.finish(at: date(daysAgo: 1).addingTimeInterval(60))

        let due = try store.milestone(of: plan, now: now)
        #expect(due.isDue && due.weeks == 8 && due.workouts == 10)

        try store.markReviewed(plan, at: now)
        let after = try store.milestone(of: plan, now: now)
        #expect(!after.isDue && after.workouts == 0)
    }

    @Test func liftsUpCompareOnlyTheSameRepRange() throws {
        let plan = try create()
        try train(plan, daysAgo: 50, weights: [Self.squat: 60, Self.press: 40, Self.curl: 20])
        try train(plan, daysAgo: 30, weights: [Self.squat: 65, Self.press: 40, Self.curl: 20])
        try train(plan, daysAgo: 1, weights: [Self.squat: 70, Self.press: 37.5, Self.curl: 25])
        let gains = try store.liftsUp(in: plan, workouts: 3)
        #expect(gains.map(\.exerciseID) == [Self.curl, Self.squat])
        #expect(gains.map(\.fromKilograms) == [20, 60])
        #expect(gains.map(\.toKilograms) == [25, 70])
        // Only the newest two are looked at.
        #expect(try store.liftsUp(in: plan, workouts: 2).map(\.fromKilograms) == [20, 65])
        #expect(try store.liftsUp(in: plan, workouts: 0).isEmpty)

        // Another range is another lift: more weight for fewer reps is not counted against the old one.
        let routine = try store.routines(of: plan)[0]
        for set in routine.orderedExercises[0].orderedSets { (set.targetRepsLower, set.targetRepsUpper) = (3, 5) }
        try train(plan, daysAgo: 0, weights: [Self.squat: 90], reps: 5)
        let squat = try store.liftsUp(in: plan, workouts: 4).first { $0.exerciseID == Self.squat }
        #expect(squat?.toKilograms == 70)
    }

    @Test func setsBelowTheRangeAreNotALift() throws {
        let plan = try create()
        try train(plan, daysAgo: 20, weights: [Self.squat: 60])
        try train(plan, daysAgo: 1, weights: [Self.squat: 100], reps: 2)
        #expect(try store.liftsUp(in: plan, workouts: 2).isEmpty)
    }

    @Test func stalledNeedsSixTimesWithoutProgress() throws {
        let plan = try create()
        for index in 0..<5 { try train(plan, daysAgo: 30 - index, weights: [Self.curl: 20]) }
        #expect(try store.stalledExerciseIDs(in: plan).isEmpty)
        try train(plan, daysAgo: 2, weights: [Self.curl: 20, Self.squat: 45])
        #expect(try store.stalledExerciseIDs(in: plan) == [Self.press, Self.curl])
        // One more rep than six times ago is progress.
        try train(plan, daysAgo: 1, weights: [Self.curl: 20], reps: 9)
        #expect(try store.stalledExerciseIDs(in: plan).isEmpty)
    }

    @Test func stallRule() {
        let flat = PlanSession(weightKilograms: 50, reps: 24)
        func sessions(_ newest: PlanSession) -> [PlanSession] { [newest] + Array(repeating: flat, count: 5) }
        #expect(PlanSession.isStalled(newestFirst: sessions(flat)))
        #expect(PlanSession.isStalled(newestFirst: sessions(.init(weightKilograms: 45, reps: 30))))
        #expect(!PlanSession.isStalled(newestFirst: sessions(.init(weightKilograms: 52.5, reps: 18))))
        #expect(!PlanSession.isStalled(newestFirst: sessions(.init(weightKilograms: 50, reps: 25))))
        #expect(!PlanSession.isStalled(newestFirst: Array(repeating: flat, count: 5)))
    }

    @Test func recentExercisesAreNewestFirst() throws {
        let plan = try create()
        try train(plan, daysAgo: 3)
        #expect(try store.recentExerciseIDs() == [Self.squat, Self.press, Self.curl])
    }

    @Test func freshenKeepsMainLiftsEvenWhenStalled() throws {
        let plan = try create()
        for index in 0..<6 { try train(plan, daysAgo: 20 - index) }
        let result = try store.freshening(of: plan, avoiding: [], definition: definition)
        #expect(!result.swaps.isEmpty)
        #expect(result.swaps.allSatisfy { $0.oldID == Self.curl })
    }

    @Test func onlyChosenSwapsAreMade() throws {
        let plan = try create()
        let original = try store.drafts(of: plan)
        let result = try store.freshening(of: plan, avoiding: [], definition: definition)
        #expect(result.swaps.map(\.day) == [0, 1])
        #expect(result.days(from: original, keeping: []) == original)
        let first = result.days(from: original, keeping: [result.swaps[0]])
        #expect(first[0].exercises.map(\.exerciseID) == [Self.squat, Self.press, result.swaps[0].newID])
        #expect(first[1] == original[1])
        let all = result.days(from: original, keeping: Set(result.swaps))
        #expect(all.map { $0.exercises.map(\.exerciseID) } == result.days.map { $0.exercises.map(\.exerciseID) })
    }

    @Test func refreshKeepsRoutinesNamesAndWeightsAndMarksReviewed() throws {
        let plan = try create()
        let routines = try store.routines(of: plan)
        for set in routines[0].orderedExercises[0].orderedSets { set.weightKilograms = 62.5 }
        try container.mainContext.save()
        let kept = routines[0].orderedExercises[0].id
        let ids = plan.routineIDs
        let original = try store.drafts(of: plan)
        let result = try store.freshening(of: plan, avoiding: [], definition: definition)
        var days = result.days(from: original, keeping: Set(result.swaps))
        days[0].name = "Something Else"
        try store.refresh(plan, days: days, at: now)

        let other = PlanStore(context: ModelContext(container))
        let saved = try #require(try other.all().first)
        let stored = try other.routines(of: saved)
        #expect(saved.routineIDs == ids)
        #expect(stored.map(\.name) == ["A", "B"])
        #expect(stored[0].orderedExercises[0].id == kept)
        #expect(stored[0].orderedExercises[0].orderedSets.map(\.weightKilograms) == [62.5, 62.5, 62.5])
        #expect(stored[0].orderedExercises[2].exerciseID == result.swaps[0].newID)
        #expect(try reviewed() == now)
        #expect(try rewritten() == nil)
    }

    @Test func aFailedRefreshIsSavedWithItsReviewLater() throws {
        let plan = try create()
        let original = try store.drafts(of: plan)
        let result = try store.freshening(of: plan, avoiding: [], definition: definition)
        disk.isFull = true
        #expect(throws: SaveError.self) {
            try store.refresh(plan, days: result.days(from: original, keeping: Set(result.swaps)), at: now)
        }
        #expect(try reviewed() == nil)
        #expect(try PlanStore(context: ModelContext(container)).drafts(of: storedPlan(in: ModelContext(container))) == original)
        disk.isFull = false
        try store.rename(plan, to: "Plan")
        #expect(try reviewed() == now)
        let stored = try PlanStore(context: ModelContext(container)).drafts(of: storedPlan(in: ModelContext(container)))
        #expect(stored[0].exercises.map(\.exerciseID).last == result.swaps[0].newID)
    }

    private func storedPlan(in context: ModelContext) throws -> TrainingPlan {
        try #require(try PlanStore(context: context).all().first)
    }

    @Test func refreshWritesNothingWhenADayWasAddedSince() throws {
        let plan = try create()
        let days = try store.drafts(of: plan)
        #expect(throws: PlanChangedError.self) { try store.refresh(plan, days: [days[0]], at: now) }
        #expect(try reviewed() == nil)
        #expect(try store.drafts(of: plan) == days)
    }

    @Test func replaceSavesTheReviewWithTheChange() throws {
        let plan = try create()
        try store.markReviewed(plan, at: date(daysAgo: 5))
        let days = try store.drafts(of: plan)
        disk.isFull = true
        #expect(throws: SaveError.self) {
            try store.replace(plan, name: "New", request: nil, days: [days[0]], at: now)
        }
        #expect(try reviewed() == date(daysAgo: 5))
        #expect(try storedPlan(in: ModelContext(container)).name == "Plan")
        disk.isFull = false
        try store.replace(plan, name: "New", request: nil, days: [days[0]], at: now)
        #expect(try reviewed() == now)
        #expect(try rewritten() == now)
        #expect(try storedPlan(in: ModelContext(container)).name == "New")
        // Carrying on later does not forget when it was rewritten.
        try store.markReviewed(plan, at: now.addingTimeInterval(60))
        #expect(try rewritten() == now)
    }

    @Test func workoutsFromBeforeARewriteAreNotCalledUnfinished() throws {
        let plan = try create(sets: 3)
        try train(plan, daysAgo: 3, reps: 10)
        var days = try store.drafts(of: plan)
        var squat = days[0].exercises[0]
        squat.addSet()
        days[0].update(squat)
        try store.replace(plan, name: "Plan", request: nil, days: days, at: date(daysAgo: 2))
        let workout = try session.start(try store.routines(of: plan)[0], at: date(daysAgo: 1))
        let reader = ProgressionReader(
            context: container.mainContext, steps: WeightSteps(unit: .kilograms))
        let reading = try #require(try reader.reading(
            for: workout.orderedExercises[0], definition: ExerciseCatalog.bundled[Self.squat]!, now: now))
        #expect(reading.suggestion.reason != .finishAllSets)
        #expect(reading.plannedSets == 4)
    }

    @Test func anActiveWorkoutKeepsItsOwnSetsWhenThePlanIsRewritten() throws {
        let plan = try create(sets: 3)
        let workout = try session.start(try store.routines(of: plan)[0], at: date(daysAgo: 0))
        var days = try store.drafts(of: plan)
        var squat = days[0].exercises[0]
        squat.addSet()
        days[0].update(squat)
        try store.replace(plan, name: "Plan", request: nil, days: days, at: now.addingTimeInterval(60))
        let reader = ProgressionReader(context: container.mainContext, steps: WeightSteps(unit: .kilograms))
        let reading = try #require(try reader.reading(
            for: workout.orderedExercises[0], definition: ExerciseCatalog.bundled[Self.squat]!, now: now))
        #expect(reading.plannedSets == nil)
    }
}
