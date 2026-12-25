import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct SteadinessTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let history: WorkoutHistory
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
        history = WorkoutHistory(context: container.mainContext)
    }

    private func saved() throws -> [SteadinessAnswer] {
        try ModelContext(container).fetch(FetchDescriptor<SteadinessAnswer>())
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
        let ids = [first.id, second.id]
        #expect(try history.steadiness(for: ids) == [first.id: true, second.id: false])
        try store.setSteady(false, for: first)
        #expect(try history.steadiness(for: [first.id]) == [first.id: false])
        #expect(try saved().count == 2)
        try store.setSteady(nil, for: first)
        #expect(try history.steadiness(for: ids) == [second.id: false])
        #expect(try history.steadiness(for: []) == [:])
    }

    @Test func theNewestDuplicateWins() throws {
        let id = UUID()
        let context = container.mainContext
        context.insert(SteadinessAnswer(workoutExerciseID: id, isSteady: false, answeredAt: .now))
        context.insert(SteadinessAnswer(workoutExerciseID: id, isSteady: true, answeredAt: .distantPast))
        try context.save()
        #expect(try history.steadiness(for: [id]) == [id: false])
    }

    @Test func removingAnExerciseDeletesItsAnswer() throws {
        let (_, first, second) = try workout()
        try store.remove(second)
        #expect(try saved().map(\.workoutExerciseID) == [first.id])
    }

    @Test func removingThroughAnEditDeletesItsAnswer() throws {
        let (workout, first, second) = try workout()
        try store.edit(workout) { workout in
            workout.exercises?.removeAll { $0 === first }
            store.context.delete(first)
        }
        #expect(try saved().map(\.workoutExerciseID) == [second.id])
    }

    @Test func finishingDeletesAnswersOfDroppedExercises() throws {
        let (_, first, _) = try workout()
        try store.finish()
        #expect(try saved().map(\.workoutExerciseID) == [first.id])
    }

    @Test func discardingAndDeletingDeleteAnswers() throws {
        _ = try workout()
        try store.discard()
        #expect(try saved().isEmpty)
        let (finished, _, _) = try workout()
        try store.finish()
        try store.delete(finished)
        #expect(try saved().isEmpty)
    }
}
