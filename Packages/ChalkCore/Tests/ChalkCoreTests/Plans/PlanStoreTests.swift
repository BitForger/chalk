import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct PlanStoreTests {
    final class Disk {
        var isFull = false
        func save(_ context: ModelContext) throws {
            if isFull { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
    }

    let disk = Disk()
    let container: ModelContainer
    let session: WorkoutSessionStore
    let store: PlanStore
    let routines: RoutineStore

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
        store = PlanStore(context: container.mainContext, save: disk.save)
        routines = RoutineStore(context: container.mainContext)
    }

    private func proposal(_ days: [String] = ["A", "B", "C"]) -> PlanProposal {
        PlanProposal(name: " Plan ", request: PlanRequest(), days: days.map { name in
            .init(name: name, exercises: [
                .init(exerciseID: "Barbell_Squat", sets: 3, repsLower: 6, repsUpper: 10),
                .init(exerciseID: "Plank", sets: 2, repsLower: 8, repsUpper: 8),
            ])
        })
    }

    private func create(_ days: [String] = ["A", "B", "C"]) throws -> TrainingPlan {
        try store.create(proposal(days)) { $0 == "Plank" ? nil : "Squat" }
    }

    private func days(_ names: [String]) -> [RoutineDraft] {
        names.map { name in
            var draft = RoutineDraft()
            draft.name = name
            draft.add(ExerciseCatalog.bundled["Pullups"]!)
            return draft
        }
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }

    private func saved() -> PlanStore { PlanStore(context: ModelContext(container)) }

    /// Does a routine and finishes it.
    private func finish(_ routine: Routine, at time: Double) throws -> Workout {
        let workout = try session.start(routine, at: Date(timeIntervalSinceReferenceDate: time))
        try session.setCompleted(true, workout.orderedExercises[0].orderedSets[0])
        return try session.finish(at: Date(timeIntervalSinceReferenceDate: time + 60))
    }

    private func next(_ plan: TrainingPlan) throws -> String? { try store.nextRoutine(in: plan)?.name }

    @Test func createStoresRoutinesWithRangesAndNoWeight() throws {
        try routines.save(days(["Mine"])[0])
        let plan = try create()
        #expect(plan.name == "Plan")
        #expect(plan.request == PlanRequest())
        #expect(plan.sharedID == plan.id)
        let other = saved()
        let stored = try #require(try other.all().first)
        let days = try other.routines(of: stored)
        #expect(days.map(\.name) == ["A", "B", "C"])
        #expect(days.map(\.sortIndex) == [1, 2, 3])
        #expect(days[0].orderedExercises.map(\.exerciseName) == ["Squat", "Plank"])
        let sets = days[0].orderedExercises[0].orderedSets
        #expect(sets.map(\.sortIndex) == [0, 1, 2])
        #expect(sets.allSatisfy { $0.weightKilograms == nil && $0.targetRepsLower == 6 && $0.targetRepsUpper == 10 })
        #expect(days[0].orderedExercises[1].orderedSets.map(\.targetRepsUpper) == [8, 8])
        #expect(try store.plan(containing: days[1].id)?.id == plan.id)
        #expect(try store.plan(containing: UUID()) == nil)
        #expect(try store.plan(sharedID: plan.id)?.id == plan.id)
        #expect(try store.plan(sharedID: UUID()) == nil)
    }

    @Test func aReceivedPlanKeepsItsSharedIDAndPlansAreOrdered() throws {
        let first = try create(["A"])
        let shared = UUID()
        let second = try store.create(name: "Sent", request: nil, sharedID: shared, days: days(["X"]))
        #expect(second.sharedID == shared && second.request == nil)
        #expect(try store.all().map(\.name) == ["Plan", "Sent"])
        try store.reorder([second, first])
        #expect(try saved().all().map(\.name) == ["Sent", "Plan"])
        try store.rename(first, to: " Renamed ")
        #expect(try saved().all().map(\.name) == ["Sent", "Renamed"])
    }

    @Test func unreadableRequestIsNil() throws {
        let plan = try create()
        plan.requestData = Data("{\"goal\":\"fly\"}".utf8)
        #expect(plan.request == nil)
    }

    @Test func aFailedCreateLeavesNothingAndCanBeRetried() throws {
        disk.isFull = true
        #expect(throws: NotCreatedError.self) { try create() }
        #expect(try store.all().isEmpty)
        #expect(try routines.all().isEmpty)
        disk.isFull = false
        _ = try create()
        #expect(try count(TrainingPlan.self) == 1)
        #expect(try count(Routine.self) == 3)
        #expect(try count(RoutineExercise.self) == 6)
        #expect(try count(RoutineSet.self) == 15)
    }

    @Test func replaceKeepsRoutineIDsAndHistory() throws {
        let plan = try create()
        let before = try store.routines(of: plan).map(\.id)
        let workout = try finish(store.routines(of: plan)[0], at: 1000)

        try store.replace(plan, name: "Two", request: nil, days: days(["X", "Y"]))
        var after = try saved().routines(of: try #require(try saved().all().first))
        #expect(after.map(\.id) == Array(before.prefix(2)))
        #expect(after.map(\.name) == ["X", "Y"])
        #expect(after[0].orderedExercises.map(\.exerciseID) == ["Pullups"])
        #expect(plan.name == "Two" && plan.request == nil)
        #expect(workout.routineID == before[0])
        #expect(try count(Routine.self) == 2)
        #expect(try count(RoutineExercise.self) == 2)
        #expect(try count(RoutineSet.self) == 2)
        #expect(try count(Workout.self) == 1)

        try store.replace(plan, name: "Four", request: PlanRequest(), days: days(["1", "2", "3", "4"]))
        after = try store.routines(of: plan)
        #expect(after.map(\.name) == ["1", "2", "3", "4"])
        #expect(after.prefix(2).map(\.id) == Array(before.prefix(2)))
        #expect(after.map(\.sortIndex) == [0, 1, 2, 3])
        #expect(try next(plan) == "2")
    }

    @Test func aFailedReplaceIsKeptAndSavedByTheNextChange() throws {
        let plan = try create()
        disk.isFull = true
        #expect(throws: SaveError.self) { try store.replace(plan, name: "New", request: nil, days: days(["X"])) }
        #expect(try store.routines(of: plan).map(\.name) == ["X"])
        #expect(try saved().all().map(\.name) == ["Plan"])
        disk.isFull = false
        try store.rename(plan, to: "Newer")
        #expect(try saved().all().map(\.name) == ["Newer"])
        #expect(try count(Routine.self) == 1)
    }

    @Test func deleteRemovesRoutinesButNeverWorkouts() throws {
        try routines.save(days(["Mine"])[0])
        let plan = try create()
        _ = try finish(store.routines(of: plan)[0], at: 1000)
        disk.isFull = true
        #expect(throws: SaveError.self) { try store.delete(plan) }
        disk.isFull = false
        let other = try create(["Z"])
        #expect(try saved().all().map(\.id) == [other.id])
        #expect(try routines.all().map(\.name) == ["Mine", "Z"])
        #expect(try count(Workout.self) == 1)
    }

    @Test func upNextFollowsTheRoutineDoneLast() throws {
        #expect(try store.upNext() == nil)
        let all = try days(["A", "B", "C"]).map { try routines.save($0) }
        #expect(try store.upNext()?.name == "A")
        _ = try finish(all[0], at: 1000)
        #expect(try store.upNext()?.name == "B")
        _ = try finish(all[2], at: 2000)
        #expect(try store.upNext()?.name == "A")
    }

    @Test func upNextComesFromThePlanUsedLast() throws {
        let mine = try routines.save(days(["Mine"])[0])
        _ = try create()
        let second = try create(["X", "Y"])
        #expect(try store.upNext()?.name == "A")
        _ = try finish(try store.routines(of: second)[0], at: 1000)
        #expect(try store.upNext()?.name == "Y")
        // A routine outside the plans does not end one.
        _ = try finish(mine, at: 2000)
        #expect(try store.upNext()?.name == "Y")
    }

    @Test func nextRoutineRunsInOrderAndWraps() throws {
        let plan = try create()
        let days = try store.routines(of: plan)
        #expect(try next(plan) == "A")
        _ = try finish(days[0], at: 1000)
        #expect(try next(plan) == "B")
        _ = try finish(days[2], at: 2000)
        #expect(try next(plan) == "A")
        // The newest by start counts, not the last one saved.
        _ = try finish(days[1], at: 500)
        #expect(try next(plan) == "A")
        // A workout in progress and one from another routine do not count.
        let mine = try routines.save(self.days(["Mine"])[0])
        _ = try finish(mine, at: 3000)
        try session.start(days[0], at: Date(timeIntervalSinceReferenceDate: 4000))
        #expect(try next(plan) == "A")
    }

    @Test func nextRoutineSkipsDeletedOnes() throws {
        let plan = try create(["A", "B", "C", "D"])
        let days = try store.routines(of: plan)
        _ = try finish(days[1], at: 1000)
        try routines.delete(days[1])
        #expect(try store.routines(of: plan).map(\.name) == ["A", "C", "D"])
        #expect(try next(plan) == "C")
        try routines.delete(days[2])
        #expect(try next(plan) == "D")
        try routines.delete(days[3])
        #expect(try next(plan) == "A")
        try routines.delete(days[0])
        #expect(try next(plan) == nil)
    }

    @Test func replacingAnExerciseClearsWeightsAndKeepsRanges() throws {
        let plan = try create()
        for routine in try store.routines(of: plan) {
            for set in routine.orderedExercises[0].orderedSets { set.weightKilograms = 80 }
        }
        let front = ExerciseDefinition(id: "Front", name: "Front Squat")
        try store.replaceExercise("Barbell_Squat", with: front, in: plan)
        let other = saved()
        for routine in try other.routines(of: try #require(try other.all().first)) {
            let exercise = routine.orderedExercises[0]
            #expect((exercise.exerciseID, exercise.exerciseName) == ("Front", "Front Squat"))
            #expect(exercise.orderedSets.count == 3)
            #expect(exercise.orderedSets.allSatisfy { $0.weightKilograms == nil && $0.targetRepsLower == 6 })
            #expect(routine.orderedExercises[1].exerciseID == "Plank")
        }
        for set in try store.routines(of: plan)[0].orderedExercises[0].orderedSets { set.weightKilograms = 50 }
        try store.replaceExercise("Front", with: front, in: plan)
        #expect(try store.routines(of: plan)[0].orderedExercises[0].orderedSets[0].weightKilograms == 50)
        disk.isFull = true
        #expect(throws: SaveError.self) {
            try store.replaceExercise("Plank", with: front, in: plan)
        }
    }
}
