import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// An editor or sheet can still hold what another device has deleted or changed meanwhile.
@MainActor @Suite struct DeletedElsewhereTests {
    let container: ModelContainer
    let routines: RoutineStore
    let plans: PlanStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    init() throws {
        container = try ChalkStore.inMemory()
        routines = RoutineStore(context: container.mainContext)
        plans = PlanStore(context: container.mainContext)
    }

    private var stored: ModelContext { ModelContext(container) }

    private func draft(_ name: String) -> RoutineDraft {
        var draft = RoutineDraft()
        draft.name = name
        draft.add(squat)
        return draft
    }

    private func deleteAll<Model: PersistentModel>(_ type: Model.Type) throws {
        try elsewhere(container) { context in try context.all(type).forEach(context.delete) }
    }

    /// A routine stored elsewhere, so that its exercises were never read here.
    private func heldRoutine() throws -> Routine {
        try elsewhere(container) { _ = RoutineStore(context: $0).insert(draft("Legs"), at: 0) }
        return try #require(try routines.all().first)
    }

    private func plan() throws -> TrainingPlan {
        try plans.create(name: "Plan", request: nil, days: [draft("Day")])
    }

    @Test func savingADeletedRoutineMakesItAnew() throws {
        let routine = try heldRoutine()
        try deleteAll(Routine.self)
        let saved = try routines.save(draft("Legs again"), to: routine)
        #expect(saved !== routine)
        #expect(try stored.all(Routine.self).map(\.name) == ["Legs again"])
    }

    @Test func aDeletedRoutineCanBeNeitherCopiedNorStartedAndDeletingItIsQuiet() throws {
        let session = try WorkoutSessionStore(context: container.mainContext)
        let routine = try heldRoutine()
        try deleteAll(Routine.self)
        #expect(throws: SessionError.routineDeleted) { try session.start(routine) }
        #expect(session.active == nil)
        try routines.duplicate(routine)
        try routines.delete(routine)
        #expect(try stored.all(Routine.self).isEmpty)
        #expect(try stored.all(Workout.self).isEmpty)
    }

    @Test func aDeletedWorkoutMakesNoRoutine() throws {
        try elsewhere(container) { insertWorkout("Done", startedAt: .now, endedAt: .now, into: $0) }
        let workout = try #require(try container.mainContext.all(Workout.self).first)
        try deleteAll(Workout.self)
        #expect(throws: SessionError.deleted) { try routines.create(from: workout) }
        #expect(try stored.all(Routine.self).isEmpty)
    }

    @Test func reorderingKeepsChangesFromElsewhereAndSkipsDeletedRoutines() throws {
        let first = try routines.save(draft("A"))
        let second = try routines.save(draft("B"))
        let third = try routines.save(draft("C"))
        try elsewhere(container) { context in
            for routine in try context.all(Routine.self) {
                if routine.name == "A" { routine.name = "A renamed" }
                if routine.name == "B" { context.delete(routine) }
            }
        }
        try routines.reorder([third, second, first])
        #expect(try RoutineStore(context: stored).all().map(\.name) == ["C", "A renamed"])
    }

    @Test(arguments: ["reviewed", "refresh", "replace", "rename", "swap", "delete"])
    func nothingIsWrittenForADeletedPlan(action: String) throws {
        let plan = try plan()
        try elsewhere(container) { context in
            try context.all(TrainingPlan.self).forEach(context.delete)
        }
        switch action {
        case "reviewed": try plans.markReviewed(plan)
        case "refresh": try plans.refresh(plan, days: [draft("New")])
        case "replace": try plans.replace(plan, name: "New", request: nil, days: [draft("New"), draft("More")])
        case "rename": try plans.rename(plan, to: "New")
        case "swap": try plans.replaceExercise(squat.id, with: ExerciseCatalog.bundled["Pullups"]!, in: plan)
        default: try plans.delete(plan)
        }
        #expect(try stored.all(TrainingPlan.self).isEmpty)
        #expect(try stored.all(PlanReview.self).isEmpty)
        // The other device decides what became of the routines.
        #expect(try stored.all(Routine.self).map(\.name) == ["Day"])
        #expect(try stored.all(RoutineExercise.self).map(\.exerciseID) == [squat.id])
    }

    @Test func aPreferenceDeletedElsewhereIsStoredAgain() throws {
        let library = try ExerciseLibrary(context: container.mainContext)
        try library.setFavorite(true, for: squat.id)
        try deleteAll(ExercisePreference.self)
        try library.setHidden(true, for: squat.id)
        let preferences = try stored.all(ExercisePreference.self)
        #expect(preferences.map(\.isHidden) == [true])
        #expect(!library.isFavorite(squat.id))
    }

    @Test func aPreferenceChangedElsewhereIsNotUndone() throws {
        let library = try ExerciseLibrary(context: container.mainContext)
        try library.setFavorite(true, for: squat.id)
        try elsewhere(container) { context in
            for preference in try context.all(ExercisePreference.self) {
                preference.note = "Belt"
                preference.updatedAt = .now
            }
        }
        try library.setHidden(true, for: squat.id)
        let preference = try #require(try stored.all(ExercisePreference.self).first)
        #expect(preference.note == "Belt")
        #expect(preference.isFavorite && preference.isHidden)
        #expect(library.note(for: squat.id) == "Belt")
    }
}
