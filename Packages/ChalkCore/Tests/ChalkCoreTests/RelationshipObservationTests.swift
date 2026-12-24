import Foundation
import Observation
import SwiftData
import Synchronization
import Testing
@testable import ChalkCore

/// Screens read a workout's exercises and sets directly, so adding one has to reach them on every iOS version.
@MainActor
struct RelationshipObservationTests {
    private let container: ModelContainer
    private let session: WorkoutSessionStore

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
    }

    @Test func addingTheFirstExerciseTellsObservers() throws {
        let workout = try session.startEmpty()
        let isTold = observe { _ = workout.orderedExercises.count }
        try session.addExercise(ExerciseCatalog.bundled.exercises[0], to: workout)
        #expect(workout.orderedExercises.count == 1)
        #expect(workout.orderedExercises.first?.orderedSets.count == 1)
        #expect(isTold())
    }

    @Test func addingASetTellsObservers() throws {
        let workout = try session.startEmpty()
        let exercise = try session.addExercise(ExerciseCatalog.bundled.exercises[0], to: workout)
        let isTold = observe { _ = exercise.orderedSets.count }
        try session.addSet(to: exercise)
        #expect(exercise.orderedSets.count == 2)
        #expect(isTold())
    }

    private func observe(_ read: () -> Void) -> () -> Bool {
        let flag = Flag()
        withObservationTracking(read) { flag.value.withLock { $0 = true } }
        return { flag.value.withLock { $0 } }
    }

    private final class Flag: Sendable {
        let value = Mutex(false)
    }
}

/// A row can be drawn once more after its model was deleted. Reading a relationship then crashed iOS 18.
@MainActor
struct DeletedModelTests {
    @Test func deletedModelsReadAsEmpty() throws {
        let container = try ChalkStore.inMemory()
        let session = try WorkoutSessionStore(context: container.mainContext)
        let workout = try session.startEmpty()
        let exercise = try session.addExercise(ExerciseCatalog.bundled.exercises[0], to: workout)
        let set = exercise.orderedSets[0]
        try session.remove(exercise)
        #expect(exercise.orderedSets.isEmpty)
        #expect(set.weightKilograms == nil)
        try session.discard()
        #expect(workout.orderedExercises.isEmpty)
    }

    @Test func newModelsCanBeReadBeforeTheyAreStored() {
        let exercise = WorkoutExercise(exerciseID: "a", exerciseName: "A")
        exercise.append(WorkoutSet())
        #expect(exercise.orderedSets.count == 1)
    }
}
