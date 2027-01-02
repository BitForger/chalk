import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct RoutineGoalTests {
    let container: ModelContainer
    let store: RoutineStore
    let plans: PlanStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!
    let curl = ExerciseCatalog.bundled["Barbell_Curl"]!
    let plank = ExerciseCatalog.bundled["Plank"]!

    init() throws {
        container = try ChalkStore.inMemory()
        store = RoutineStore(context: container.mainContext)
        plans = PlanStore(context: container.mainContext)
    }

    private func draft(goal: PlanGoal? = nil) -> RoutineDraft {
        var draft = RoutineDraft()
        draft.name = "Mine"
        draft.add(squat)
        draft.goal = goal
        return draft
    }

    private func plan(_ goal: PlanGoal) throws -> TrainingPlan {
        var request = PlanRequest()
        request.goal = goal
        return try plans.create(name: "Plan", request: request, days: [draft()])
    }

    private func stored() throws -> [PlanGoal?] {
        try ModelContext(container).fetch(FetchDescriptor<Routine>()).filter { $0.goalRaw != nil }.map(\.goal)
    }

    @Test func goalsGiveRepRanges() {
        func reps(_ goal: PlanGoal, _ exercise: ExerciseDefinition, _ experience: PlanExperience = .experienced) -> ClosedRange<Int>? {
            goal.reps(for: exercise, experience: experience)
        }
        #expect(reps(.getStronger, squat) == 3...6)
        #expect(reps(.getStronger, squat, .beginner) == 5...8)
        #expect(reps(.getStronger, curl) == 8...12)
        #expect(reps(.buildMuscle, squat) == 8...12)
        #expect(reps(.buildMuscle, curl) == 10...15)
        #expect(reps(.generalFitness, squat) == 8...12)
        #expect(reps(.generalFitness, ExerciseCatalog.bundled["Pullups"]!) == 5...10)
        #expect(reps(.buildMuscle, plank) == nil)
        // An exercise plans don't know, such as one the user made.
        let own = ExerciseDefinition(id: "own", name: "Own", primaryMuscles: [.biceps])
        #expect(reps(.buildMuscle, own) == 10...15 && reps(.getStronger, own) == 8...12)
    }

    @Test func itStartsAsThePlansGoalUntilOneIsChosen() throws {
        #expect(try store.goal(of: nil) == .generalFitness)
        let plan = try plan(.getStronger)
        let planned = try #require(try plans.routines(of: plan).first)
        #expect(try store.goal(of: planned) == .getStronger)
        #expect(try store.goal(of: nil) == .getStronger)
        let own = try store.save(draft(goal: .buildMuscle))
        #expect(try store.goal(of: own) == .buildMuscle)
        #expect(try stored() == [.buildMuscle])
    }

    @Test func changingReplacesItAndADraftWithoutOneKeepsIt() throws {
        let routine = try store.save(draft(goal: .buildMuscle))
        try store.save(draft(goal: .getStronger), to: routine)
        #expect(try stored() == [.getStronger])
        try store.save(draft(), to: routine)
        #expect(try stored() == [.getStronger])
        #expect(try store.goal(of: store.duplicate(routine)) == .getStronger)
        #expect(try stored().count == 2)
    }

    @Test func itGoesWithTheRoutineAndWithARewrittenPlan() throws {
        let routine = try store.save(draft(goal: .buildMuscle))
        try store.delete(routine)
        #expect(try stored().isEmpty)

        let plan = try plan(.getStronger)
        let planned = try #require(try plans.routines(of: plan).first)
        try store.save(draft(goal: .buildMuscle), to: planned)
        try plans.replace(plan, name: "New", request: PlanRequest(), days: [draft()])
        #expect(try stored().isEmpty)
        try store.save(draft(goal: .getStronger), to: planned)
        try plans.delete(plan)
        #expect(try stored().isEmpty)
    }

    @Test func aFailedNewRoutineLeavesNoGoal() throws {
        struct Full: Error {}
        let failing = RoutineStore(context: container.mainContext) { _ in throw Full() }
        #expect(throws: SaveError.self) { try failing.save(draft(goal: .buildMuscle)) }
        try container.mainContext.save()
        #expect(try stored().isEmpty)
    }

    @Test func aMergeKeepsTheGoalChosenHere() async throws {
        let source = try TestStore(), other = try TestStore()
        let id = UUID()
        for (store, goal) in [(source, PlanGoal.getStronger), (other, .buildMuscle)] {
            let context = ModelContext(store.container)
            let routine = Routine(name: "Mine")
            (routine.id, routine.goal) = (id, goal)
            context.insert(routine)
            try context.save()
        }
        _ = try await other.transfer.restore(try await source.transfer.backup(), mode: .merge)
        #expect(try await other.transfer.backup().routines.map(\.goalRaw) == ["buildMuscle"])
    }

    /// A newer Chalk may know more goals. Saving the routine here must not lose the choice.
    @Test func anUnknownGoalIsKept() throws {
        let routine = try store.save(draft())
        routine.goalRaw = "from the future"
        #expect(routine.goal == nil)
        #expect(try store.goal(of: routine) == .generalFitness)
        try store.save(draft(), to: routine)
        #expect(routine.goalRaw == "from the future")
    }
}
