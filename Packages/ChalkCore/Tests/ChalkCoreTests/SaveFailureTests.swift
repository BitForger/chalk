import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// When storage fails, the user keeps what they typed and it is saved as soon as possible.
@MainActor @Suite struct SaveFailureTests {
    final class Disk {
        var isFull = false
        func save(_ context: ModelContext) throws {
            if isFull { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
    }

    let disk = Disk()
    let container: ModelContainer
    let store: WorkoutSessionStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext, save: disk.save)
    }

    private func saved() throws -> [Workout] {
        try ModelContext(container).fetch(FetchDescriptor<Workout>())
    }

    @Test func failedEditsAreKeptAndSavedByTheNextChange() throws {
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        let set = exercise.orderedSets[0]
        disk.isFull = true
        #expect(throws: SaveError.self) { try store.edit(workout) { _ in set.weightKilograms = 100 } }
        #expect(throws: SaveError.self) { try store.addSet(to: exercise) }
        #expect(throws: SaveError.self) { try store.remove(set) }
        #expect(exercise.orderedSets.map(\.weightKilograms) == [100])
        #expect(try saved()[0].orderedExercises[0].orderedSets.map(\.weightKilograms) == [nil])
        disk.isFull = false
        try store.edit(workout) { $0.title = "Legs" }
        let stored = try saved()[0]
        #expect(stored.title == "Legs")
        #expect(stored.orderedExercises[0].orderedSets.map(\.weightKilograms) == [100])
    }

    @Test func failedFinishIsStillFinishedAndSavedLater() throws {
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        try store.setCompleted(true, exercise.orderedSets[0])
        disk.isFull = true
        #expect(throws: SaveError.self) { try store.finish() }
        #expect(store.active == nil)
        #expect(try saved()[0].isActive)
        disk.isFull = false
        try store.saveIfNeeded()
        #expect(try !saved()[0].isActive)
    }

    @Test func retryingANewExerciseDoesNotCreateItTwice() throws {
        let library = try ExerciseLibrary(context: container.mainContext, save: disk.save)
        let draft = ExerciseDefinition(id: "", name: "Chalk Test Lift", isCustom: true)
        disk.isFull = true
        #expect(throws: NotCreatedError.self) { try library.saveCustom(draft) }
        #expect(throws: SaveError.self) { try library.setFavorite(true, for: squat.id) }
        #expect(library.isFavorite(squat.id))
        disk.isFull = false
        try library.saveCustom(draft)
        #expect(library.all.count { $0.name == "Chalk Test Lift" } == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<CustomExercise>()) == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<ExercisePreference>()).map(\.isFavorite) == [true])
    }

    @Test(arguments: [("en_US", WeightUnit.pounds), ("en_GB", .kilograms), ("de_DE", .kilograms)])
    func defaultUnit(locale: String, expected: WeightUnit) {
        #expect(WeightUnit.preferred(for: Locale(identifier: locale)) == expected)
    }
}
