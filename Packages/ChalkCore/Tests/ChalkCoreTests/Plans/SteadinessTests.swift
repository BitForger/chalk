import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct SteadinessTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
    }

    /// The stored answers by the ID of the exercise.
    private func saved() throws -> [UUID: Bool] {
        let exercises = try ModelContext(container).fetch(FetchDescriptor<WorkoutExercise>())
        return Dictionary(uniqueKeysWithValues: exercises.compactMap { exercise in
            exercise.isSteady.map { (exercise.id, $0) }
        })
    }

    /// A workout with two answered exercises, one of them with a completed set.
    private func workout() throws -> (Workout, WorkoutExercise, WorkoutExercise) {
        let workout = try store.startEmpty()
        let first = try store.addExercise(squat, to: workout)
        let second = try store.addExercise(squat, to: workout)
        try store.setCompleted(true, first.orderedSets[0])
        try store.setSteady(true, for: first)
        try store.setSteady(false, for: second)
        return (workout, first, second)
    }

    @Test func answersCanBeChangedAndRemoved() throws {
        let (_, first, second) = try workout()
        #expect(try saved() == [first.id: true, second.id: false])
        try store.setSteady(false, for: first)
        #expect(try saved() == [first.id: false, second.id: false])
        try store.setSteady(nil, for: first)
        #expect(try saved() == [second.id: false])
    }

    /// It was about the other exercise.
    @Test func swappingAnExerciseForgetsItsAnswer() throws {
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        try store.setSteady(true, for: exercise)
        try store.replaceExercise(exercise, with: ExerciseCatalog.bundled["Pullups"]!)
        #expect(try saved().isEmpty)
    }

    @Test func finishingKeepsTheAnswersOfWhatWasDone() throws {
        let (_, first, _) = try workout()
        try store.finish()
        #expect(try saved() == [first.id: true])
    }
}
