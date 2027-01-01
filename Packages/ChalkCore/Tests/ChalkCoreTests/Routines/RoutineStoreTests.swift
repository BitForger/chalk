import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct RoutineStoreTests {
    let container: ModelContainer
    let session: WorkoutSessionStore
    let store: RoutineStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!
    let pullups = ExerciseCatalog.bundled["Pullups"]!
    let plank = ExerciseCatalog.bundled["Plank"]!

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
        store = RoutineStore(context: container.mainContext)
    }

    private func draft(_ name: String, _ exercises: [ExerciseDefinition]) -> RoutineDraft {
        var draft = RoutineDraft()
        draft.name = name
        exercises.forEach { draft.add($0) }
        return draft
    }

    private func edit(_ draft: inout RoutineDraft, _ index: Int, _ change: (inout RoutineDraft.Exercise) -> Void) {
        var exercise = draft.exercises[index]
        change(&exercise)
        draft.update(exercise)
    }

    /// Reads through a separate context, so only saved data is seen.
    private func savedNames() throws -> [String] {
        let separate = ModelContext(container)
        return try RoutineStore(context: separate).all().map(\.name)
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }

    @Test func createSavesEverythingAtOnce() throws {
        var draft = draft("  Legs ", [squat, plank])
        draft.notes = "Slow"
        edit(&draft, 0) { exercise in
            exercise.sets[0].kind = .warmUp
            exercise.sets[0].weightKilograms = 60
            exercise.sets[0].repsLower = 8
            exercise.sets[0].repsUpper = 12
        }
        edit(&draft, 1) { $0.sets[0].durationSeconds = 90 }
        try store.save(draft)

        let contextCopy = ModelContext(container)
        let routine = try #require(try RoutineStore(context: contextCopy).all().first)
        #expect(routine.name == "Legs")
        #expect(routine.notes == "Slow")
        #expect(routine.orderedExercises.map(\.exerciseID) == [squat.id, plank.id])
        let set = routine.orderedExercises[0].orderedSets[0]
        #expect(set.kind == .warmUp)
        #expect(set.weightKilograms == 60)
        #expect(set.targetRepsLower == 8)
        #expect(set.targetRepsUpper == 12)
        #expect(routine.orderedExercises[1].orderedSets[0].durationSeconds == 90)
    }

    @Test func updateKeepsMatchingRowsAndDeletesTheRest() throws {
        let routine = try store.save(draft("Legs", [squat, pullups, plank]))
        let squatID = routine.orderedExercises[0].id
        var edited = RoutineDraft(routine)
        edited.remove(edited.exercises[1].id)
        edited.reorder(edited.exercises.reversed().map(\.id))
        edit(&edited, 1) { $0.addSet() }
        try store.save(edited, to: routine)

        #expect(routine.orderedExercises.map(\.exerciseID) == [plank.id, squat.id])
        #expect(routine.orderedExercises[1].id == squatID)
        #expect(routine.orderedExercises.map(\.sortIndex) == [0, 1])
        #expect(try count(Routine.self) == 1)
        #expect(try count(RoutineExercise.self) == 2)
        #expect(try count(RoutineSet.self) == 3)
    }

    @Test func savingAnUnchangedDraftChangesNothing() throws {
        try SampleData.fill(container.mainContext)
        let routine = try #require(try store.all().first)
        let odd = 61.23496995 // 135 lb
        try session.edit(session.startEmpty()) { _ in routine.orderedExercises[0].orderedSets[0].weightKilograms = odd }
        let before = RoutineDraft(routine)
        try store.save(before, to: routine)
        #expect(RoutineDraft(routine) == before)
        #expect(routine.orderedExercises[0].orderedSets[0].weightKilograms == odd)
    }

    @Test func draftIsNeverSavedByAnotherFeature() throws {
        let routine = try store.save(draft("Legs", [squat]))
        var edited = RoutineDraft(routine)
        edited.name = "Half finished"
        edited.add(plank)
        try session.startEmpty()
        #expect(try savedNames() == ["Legs"])
        #expect(try count(RoutineExercise.self) == 1)
    }

    @Test func savingADeletedRoutineCreatesItAgain() throws {
        let routine = try store.save(draft("Legs", [squat]))
        let edited = RoutineDraft(routine)
        try store.delete(routine)
        try store.save(edited, to: routine)
        #expect(try savedNames() == ["Legs"])
        #expect(try count(RoutineSet.self) == 1)
    }

    @Test func duplicateIsIndependentAndSitsBelowTheOriginal() throws {
        let first = try store.save(draft("A", [squat]))
        try store.save(draft("B", [plank]))
        let copy = try store.duplicate(first)
        #expect(try savedNames() == ["A", "A Copy", "B"])
        #expect(copy.id != first.id)
        #expect(copy.orderedExercises[0].id != first.orderedExercises[0].id)
        try store.delete(first)
        #expect(copy.orderedExercises.map(\.exerciseID) == [squat.id])
        #expect(try count(RoutineExercise.self) == 2)
    }

    @Test func clearingATimeKeepsTheTrackingOfADeletedExercise() throws {
        var draft = draft("Core", [plank])
        edit(&draft, 0) { $0.sets[0].durationSeconds = 90 }
        var reloaded = RoutineDraft(try store.save(draft))
        #expect(reloaded.exercises[0].fallbackTracking == .duration)
        edit(&reloaded, 0) { $0.sets[0].durationSeconds = nil }
        #expect(reloaded.exercises[0].fallbackTracking == .duration)
    }

    @Test func deleteKeepsWorkouts() throws {
        let routine = try store.save(draft("Legs", [squat]))
        let workout = try session.start(routine)
        try store.delete(routine)
        #expect(workout.orderedExercises.count == 1)
        #expect(try count(Routine.self) == 0)
        #expect(try count(RoutineExercise.self) == 0)
        #expect(try count(RoutineSet.self) == 0)
        #expect(try count(WorkoutSet.self) == 1)
    }

    @Test func reorderPersistsAndNewRoutinesGoLast() throws {
        for name in ["A", "B", "C"] { try store.save(draft(name, [squat])) }
        try store.reorder(try store.all().reversed())
        #expect(try savedNames() == ["C", "B", "A"])
        try store.save(draft("D", [squat]))
        #expect(try savedNames() == ["C", "B", "A", "D"])
    }

    @Test func createFromWorkoutUsesCompletedSets() throws {
        let workout = try session.startEmpty(title: "Push")
        let exercise = try session.addExercise(squat, to: workout)
        try session.addExercise(plank, to: workout)
        try session.edit(workout) { workout in
            let set = exercise.orderedSets[0]
            (set.weightKilograms, set.reps) = (100, 6)
            // Both in one superset, but the plank is never done.
            for exercise in workout.orderedExercises { exercise.supersetID = workout.id }
        }
        try session.setCompleted(true, exercise.orderedSets[0])
        let second = try session.addSet(to: exercise)
        try session.edit(workout) { _ in
            (second.targetRepsLower, second.targetRepsUpper, second.reps) = (5, 8, 7)
        }
        try session.setCompleted(true, second)
        let third = try session.addSet(to: exercise)
        try session.edit(workout) { _ in third.reps = nil }
        try session.setCompleted(true, third)
        try session.addSet(to: exercise)
        try session.finish()

        let routine = try store.create(from: workout)
        #expect(routine.name == "Push")
        #expect(routine.orderedExercises.map(\.exerciseID) == [squat.id])
        #expect(routine.orderedExercises[0].supersetID == nil)
        let sets = routine.orderedExercises[0].orderedSets
        #expect(sets.map(\.weightKilograms) == [100, 100, 100])
        #expect(sets.map(\.targetRepsLower) == [5, 5, 5], "the range that was aimed for, in every set")
        #expect(sets.map(\.targetRepsUpper) == [8, 8, 8])
        #expect(try store.create(from: workout, name: "Mine").name == "Mine")
    }

    @Test func startedWorkoutGetsTheTargets() throws {
        var draft = draft("Mixed", [squat, plank])
        edit(&draft, 0) { exercise in
            exercise.usesRepRange = true
            // Typed the wrong way round.
            (exercise.sets[0].repsLower, exercise.sets[0].repsUpper) = (12, 8)
            exercise.sets[0].weightKilograms = 80
        }
        edit(&draft, 1) { $0.sets[0].durationSeconds = 45 }
        draft.supersetWithNext(draft.exercises[0].id)
        let workout = try session.start(store.save(draft))
        let set = workout.orderedExercises[0].orderedSets[0]
        #expect(set.targetRepsLower == 8)
        #expect(set.targetRepsUpper == 12)
        #expect(set.weightKilograms == 80)
        #expect(set.reps == nil)
        #expect(workout.orderedExercises[1].orderedSets[0].durationSeconds == 45)
        #expect(workout.orderedExercises[0].supersetID != nil)
        #expect(workout.orderedExercises[0].supersetID == workout.orderedExercises[1].supersetID)
    }

    // MARK: When storage fails

    private struct DiskFull: Error {}

    private var failing: RoutineStore {
        RoutineStore(context: container.mainContext) { _ in throw DiskFull() }
    }

    @Test func failedCreateCanBeRetriedWithoutADuplicate() throws {
        let draft = draft("Legs", [squat, plank])
        #expect(throws: SaveError.self) { try failing.save(draft) }
        #expect(try store.all().isEmpty)
        try store.save(draft)
        #expect(try savedNames() == ["Legs"])
        #expect(try count(RoutineExercise.self) == 2)
        #expect(try count(RoutineSet.self) == 2)
    }

    @Test func failedDuplicateCanBeRetriedWithoutADuplicate() throws {
        let routine = try store.save(draft("A", [squat]))
        try store.save(draft("B", [plank]))
        #expect(throws: SaveError.self) { try failing.duplicate(routine) }
        #expect(try store.all().map(\.name) == ["A", "B"])
        try store.duplicate(routine)
        #expect(try savedNames() == ["A", "A Copy", "B"])
        #expect(try count(RoutineExercise.self) == 3)
    }

    @Test(arguments: [true, false])
    func failedUpdateIsKeptAndSavedLater(retries: Bool) throws {
        let routine = try store.save(draft("Legs", [squat, pullups]))
        var edited = RoutineDraft(routine)
        edited.name = "Changed"
        edited.remove(edited.exercises[0].id)
        edited.add(plank)
        edit(&edited, 0) { exercise in
            exercise.sets[0].weightKilograms = 10
            exercise.addSet()
        }
        #expect(throws: SaveError.self) { try failing.save(edited, to: routine) }
        #expect(routine.name == "Changed")
        #expect(try savedNames() == ["Legs"])

        // Either the user taps Save again, or any other feature saves next.
        if retries { try store.save(edited, to: routine) } else { try session.startEmpty() }
        let separate = ModelContext(container)
        let saved = try #require(try RoutineStore(context: separate).all().first)
        #expect(saved.name == "Changed")
        #expect(saved.orderedExercises.map(\.exerciseID) == [pullups.id, plank.id])
        #expect(saved.orderedExercises[0].orderedSets.map(\.weightKilograms) == [10, 10])
        #expect(try count(RoutineExercise.self) == 2)
        #expect(try count(RoutineSet.self) == 3)
    }

    @Test func discardingAfterAFailedUpdateBringsTheOriginalBack() throws {
        let routine = try store.save(draft("Legs", [squat, pullups]))
        let original = RoutineDraft(routine)
        var edited = original
        edited.name = "Changed"
        edited.remove(edited.exercises[0].id)
        #expect(throws: SaveError.self) { try failing.save(edited, to: routine) }
        #expect(throws: SaveError.self) { try failing.save(original, to: routine) }
        try session.startEmpty()
        #expect(try savedNames() == ["Legs"])
        #expect(routine.orderedExercises.map(\.exerciseID) == [squat.id, pullups.id])
        #expect(try count(RoutineExercise.self) == 2)
        #expect(try count(RoutineSet.self) == 2)
    }

    @Test func failedReorderAndDeleteAreKeptAndSavedLater() throws {
        for name in ["A", "B", "C"] { try store.save(draft(name, [squat])) }
        #expect(throws: SaveError.self) { try failing.reorder(store.all().reversed()) }
        let last = try #require(try store.all().last)
        #expect(throws: SaveError.self) { try failing.delete(last) }
        #expect(try store.all().map(\.name) == ["C", "B"])
        #expect(try savedNames() == ["A", "B", "C"])
        try session.startEmpty()
        #expect(try savedNames() == ["C", "B"])
        #expect(try count(RoutineSet.self) == 2)
    }
}
