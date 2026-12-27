import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct SessionAdjustmentStoreTests {
    static let choices: [(Bool, Int?)] = [false, true].flatMap { lighter in
        ([nil, 15, 20, 30, 45] as [Int?]).map { (lighter, $0) }
    }

    let fixture: AdjustFixture
    var store: WorkoutSessionStore { fixture.store }

    init() throws { fixture = try AdjustFixture() }

    private func start(ticked: Int = 0) throws -> Workout {
        let workout = try store.start(fixture.routine())
        if ticked > 0 { try fixture.tick(workout.orderedExercises[1], ticked) }
        return workout
    }

    @Test(arguments: [0, 2])
    func everyChoiceThenEveryOtherThenUndo(ticked: Int) throws {
        let workout = try start(ticked: ticked)
        let original = Shape(workout)
        var seen: [String: Shape] = [:]
        for (first, second) in Self.choices.flatMap({ a in Self.choices.map { (a, $0) } }) {
            try store.adjust(isLighter: first.0, minutes: first.1)
            try store.adjust(isLighter: second.0, minutes: second.1)
            // The result depends only on the last choice, not on what came before.
            let shape = Shape(workout)
            let key = "\(second)"
            #expect(shape == seen[key] ?? shape, "\(first) \(second)")
            seen[key] = shape
            #expect(try fixture.stored() == shape)
            try store.adjust(isLighter: false, minutes: nil)
            #expect(Shape(workout) == original, "\(first) \(second)")
            #expect(try fixture.stored() == original)
            #expect(try fixture.adjustments().isEmpty)
        }
    }

    @Test func takesOutAndRecords() throws {
        let workout = try start()
        try store.adjust(isLighter: true, minutes: nil)
        #expect(workout.setCounts == [3, 3, 3, 3, 3])
        #expect(try store.adjustment(of: workout) == SessionAdjustment(isLighter: true))
        try store.adjust(isLighter: false, minutes: 15)
        // Squat and bench are the main lifts; the routine's set weight does not count as typed.
        #expect(workout.orderedExercises.map(\.exerciseID) == Array(AdjustFixture.ids.prefix(2)))
        #expect(workout.setCounts == [3, 2])
        #expect(workout.orderedExercises.map(\.sortIndex) == [0, 1])
        #expect(try store.adjustment(of: workout) == SessionAdjustment(isLighter: false, minutes: 15, wasShortened: true))
        #expect(try fixture.adjustments().count == 1)
    }

    @Test func nothingToUndoDoesNothing() throws {
        let workout = try start()
        try store.adjust(isLighter: false, minutes: nil)
        #expect(try store.adjustment(of: workout) == nil)
        try store.discard()
        #expect(throws: SessionError.noActiveWorkout) { try store.adjust(isLighter: true, minutes: nil) }
    }

    @Test func theFocusComesFromThePlan() throws {
        let routine = try fixture.routine(exercises: ["Barbell_Curl", "Side_Lateral_Raise", "Butt_Lift_Bridge"])
        let plan = try #require(try fixture.plans.plan(containing: routine.id))
        var request = PlanRequest()
        request.focus = .hourglass
        plan.request = request
        let workout = try store.start(routine)
        try store.adjust(isLighter: false, minutes: 15)
        #expect(!workout.orderedExercises.map(\.exerciseID).contains("Barbell_Curl"))
        try store.adjust(isLighter: false, minutes: 15, focus: [.biceps])
        #expect(workout.orderedExercises.first?.exerciseID == "Barbell_Curl")
    }

    @Test func whatTheUserDeletedStaysDeleted() throws {
        let workout = try start()
        try store.adjust(isLighter: false, minutes: 20)
        let exercises = workout.orderedExercises
        #expect(workout.setCounts == [2, 2, 2])
        let deletedSet = exercises[2].orderedSets[0].id
        try store.remove(exercises[2].orderedSets[0])
        let deletedExercise = exercises[0].id
        try store.remove(exercises[0])
        try store.adjust(isLighter: false, minutes: nil)
        #expect(!workout.orderedExercises.contains { $0.id == deletedExercise })
        #expect(!workout.orderedExercises.flatMap(\.orderedSets).contains { $0.id == deletedSet })
        #expect(workout.setCounts == [4, 3, 4, 4])
        #expect(workout.orderedExercises.map(\.exerciseID) == Array(AdjustFixture.ids.dropFirst()))
    }

    @Test func whatTheUserAddedIsNeverTakenOut() throws {
        let workout = try start()
        try store.adjust(isLighter: true, minutes: 30)
        let added = try store.addExercise(ExerciseCatalog.bundled["Barbell_Deadlift"]!, to: workout)
        let set = try store.addSet(to: workout.orderedExercises[0])
        let ids = [added.orderedSets[0].id, set.id]
        // Short of undoing everything, after which the workout as it then is counts as the plan.
        for choice in Self.choices where choice.0 || choice.1 != nil {
            try store.adjust(isLighter: choice.0, minutes: choice.1)
            let present = Set(workout.orderedExercises.flatMap(\.orderedSets).map(\.id))
            #expect(present.isSuperset(of: ids), "\(choice)")
        }
        try store.adjust(isLighter: false, minutes: nil)
        #expect(workout.setCounts == [5, 4, 4, 4, 4, 1])
    }

    @Test func editsAndTypingSurviveFurtherAdjustments() throws {
        let workout = try start()
        try store.adjust(isLighter: true, minutes: nil)
        let squat = workout.orderedExercises[0]
        try store.edit(workout) { _ in
            squat.notes = "Deep"
            squat.orderedSets[2].weightKilograms = 77
        }
        try store.adjust(isLighter: false, minutes: 15)
        #expect(squat.orderedSets.contains { $0.weightKilograms == 77 })
        try store.adjust(isLighter: false, minutes: nil)
        #expect(squat.notes == "Deep")
        #expect(squat.orderedSets.map(\.weightKilograms) == [40, nil, 77, nil])
    }

    @Test func reorderingIsKeptAndRemovedItemsFollowTheirNeighbour() throws {
        let workout = try start()
        try store.adjust(isLighter: false, minutes: 20)
        let ids = workout.orderedExercises.map(\.id)
        try store.reorderExercises(in: workout, to: Array(ids.dropFirst()) + [ids[0]])
        let moved = workout.orderedExercises.map(\.exerciseID)
        #expect(moved == [AdjustFixture.ids[1], AdjustFixture.ids[2], AdjustFixture.ids[0]])
        try store.adjust(isLighter: false, minutes: nil)
        #expect(workout.orderedExercises.map(\.exerciseID)
            == [AdjustFixture.ids[1], AdjustFixture.ids[2], AdjustFixture.ids[3], AdjustFixture.ids[4], AdjustFixture.ids[0]])
        #expect(workout.orderedExercises.map(\.sortIndex) == [0, 1, 2, 3, 4])
    }

    @Test func swappingAnUntouchedExerciseKeepsTheRemovedSetsInStep() throws {
        let workout = try start()
        try store.adjust(isLighter: true, minutes: nil)
        let squat = workout.orderedExercises[0]
        try store.edit(workout) { _ in squat.orderedSets[0].weightKilograms = 50 }
        try store.replaceExercise(squat, with: ExerciseCatalog.bundled["Barbell_Deadlift"]!)
        try store.adjust(isLighter: false, minutes: nil)
        #expect(squat.exerciseID == "Barbell_Deadlift")
        #expect(squat.orderedSets.count == 4)
        #expect(squat.orderedSets.allSatisfy { $0.weightKilograms == nil && $0.targetRepsLower == 6 })
    }

    @Test func swappingAStartedExerciseMovesTheRemovedSetsToTheReplacement() throws {
        let workout = try start()
        let squat = workout.orderedExercises[0]
        try fixture.tick(squat, 1)
        try store.adjust(isLighter: true, minutes: nil)
        try store.replaceExercise(squat, with: ExerciseCatalog.bundled["Barbell_Deadlift"]!)
        let next = workout.orderedExercises[1]
        #expect(next.orderedSets.count == 2)
        try store.adjust(isLighter: false, minutes: nil)
        #expect(squat.orderedSets.count == 1)
        #expect(next.orderedSets.count == 3)
        #expect(next.orderedSets.allSatisfy { $0.weightKilograms == nil && !$0.isCompleted })
        // The copies stand for planned sets and can be taken out again.
        try store.adjust(isLighter: false, minutes: 15)
        #expect(workout.orderedExercises.flatMap(\.orderedSets).count == 5)
    }

    @Test func aRepeatedWorkoutCanBeShortened() throws {
        let first = try start()
        for exercise in first.orderedExercises { try fixture.tick(exercise, 4) }
        let done = try store.finish()
        let workout = try store.startRepeat(of: done)
        try store.adjust(isLighter: false, minutes: 15)
        #expect(workout.orderedExercises.flatMap(\.orderedSets).count == 5)
        try store.adjust(isLighter: false, minutes: nil)
        // Typing over what was filled in protects the set.
        let last = workout.orderedExercises[4].orderedSets[3]
        try store.edit(workout) { _ in last.reps = 3 }
        try store.adjust(isLighter: false, minutes: 15)
        #expect(workout.orderedExercises.flatMap(\.orderedSets).contains { $0.id == last.id })
    }

    @Test func aRelaunchBetweenAdjustAndUndoLosesNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "chalk-adjust-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Chalk.store")
        let original: Shape
        do {
            let first = try AdjustFixture(container: ChalkStore.container(at: url))
            let workout = try first.store.start(first.routine())
            try first.tick(workout.orderedExercises[0], 1)
            original = Shape(workout)
            try first.store.adjust(isLighter: true, minutes: 15)
        }
        let second = try AdjustFixture(container: ChalkStore.container(at: url))
        let workout = try #require(second.store.active)
        #expect(try second.store.adjustment(of: workout)?.minutes == 15)
        try second.store.adjust(isLighter: false, minutes: nil)
        #expect(Shape(workout) == original)
        #expect(try second.stored() == original)
    }

    @Test func failedSavesKeepTheChangeAndTheNextOneSavesIt() throws {
        let workout = try start()
        let original = Shape(workout)
        fixture.disk.isFull = true
        #expect(throws: SaveError.self) { try store.adjust(isLighter: true, minutes: 15) }
        #expect(workout.setCounts == [2 + 1, 2])
        #expect(try fixture.stored() == original)
        #expect(throws: SaveError.self) { try store.adjust(isLighter: false, minutes: nil) }
        #expect(Shape(workout) == original)
        #expect(throws: SaveError.self) { try store.adjust(isLighter: true, minutes: nil) }
        fixture.disk.isFull = false
        try store.saveIfNeeded()
        #expect(try fixture.stored() == Shape(workout))
        #expect(try fixture.adjustments().count == 1)
        try store.adjust(isLighter: false, minutes: nil)
        #expect(try fixture.stored() == original)
    }

    @Test func observersAreToldOncePerAdjustment() throws {
        final class Spy: WorkoutObserver {
            var changes = 0
            func workoutDidChange(_ workout: Workout) { changes += 1 }
        }
        _ = try start()
        let spy = Spy()
        store.add(observer: spy)
        try store.adjust(isLighter: true, minutes: nil)
        try store.adjust(isLighter: false, minutes: nil)
        #expect(spy.changes == 2)
    }

    @Test func finishingDropsWhatWasRemovedButKeepsTheRecord() throws {
        let workout = try start(ticked: 1)
        try store.adjust(isLighter: true, minutes: 15)
        #expect(try fixture.adjustments()[0].removedData != nil)
        try store.finish()
        let record = try #require(try fixture.adjustments().first)
        #expect(record.removedData == nil)
        #expect((record.workoutID, record.isLighter, record.minutes) == (workout.id, true, 15))
        try store.delete(workout)
        #expect(try fixture.adjustments().isEmpty)
    }

    @Test func discardingDeletesTheRecord() throws {
        _ = try start()
        try store.adjust(isLighter: true, minutes: nil)
        try store.discard()
        #expect(try fixture.adjustments().isEmpty)
    }

    @Test func theNextRoutineStillAdvances() throws {
        let days = ["A", "B"].map {
            PlanProposal.Day(name: $0, exercises: [.init(exerciseID: "Barbell_Squat", sets: 3, repsLower: 6, repsUpper: 10)])
        }
        let plan = try fixture.plans.create(PlanProposal(name: "P", request: PlanRequest(), days: days)) { $0 }
        let workout = try store.start(try #require(try fixture.plans.nextRoutine(in: plan)))
        try store.adjust(isLighter: true, minutes: 15)
        try fixture.tick(workout.orderedExercises[0], 1)
        try store.finish()
        #expect(try fixture.plans.nextRoutine(in: plan)?.name == "B")
    }

    @Test func reviewsAreRememberedAndGoWithThePlan() throws {
        _ = try fixture.routine()
        let plan = try #require(try fixture.plans.all().first)
        #expect(try fixture.plans.lastReview(of: plan) == nil)
        let date = Date(timeIntervalSinceReferenceDate: 1000)
        try fixture.plans.markReviewed(plan, at: date)
        try fixture.plans.markReviewed(plan, at: date + 5)
        #expect(try fixture.plans.lastReview(of: plan) == date + 5)
        #expect(try ModelContext(fixture.container).fetchCount(FetchDescriptor<PlanReview>()) == 1)
        fixture.context.insert(PlanReview(planID: plan.id, reviewedAt: date))
        #expect(try fixture.plans.lastReview(of: plan) == date + 5)
        try fixture.plans.delete(plan)
        #expect(try ModelContext(fixture.container).fetchCount(FetchDescriptor<PlanReview>()) == 0)
    }
}
