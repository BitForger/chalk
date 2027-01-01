import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// Another context deletes what the main context holds, as an iCloud import does. iOS 18 traps on reading a value of
/// such a model that was not loaded yet, so a failure here ends the test run there.
@MainActor @Suite struct ChangedElsewhereTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ChalkStore.inMemory()
        context.autosaveEnabled = false
        try elsewhere(container) {
            let routine = Routine(name: "Push")
            $0.insert(routine)
            for index in 0..<3 {
                let exercise = RoutineExercise(exerciseID: "e\(index)", exerciseName: "E\(index)", sortIndex: index)
                routine.append(exercise)
                exercise.append(RoutineSet(sortIndex: 0, weightKilograms: 10))
                exercise.append(RoutineSet(sortIndex: 1, weightKilograms: 20))
            }
        }
    }

    private func routine() throws -> Routine { try #require(try context.all(Routine.self).first) }

    private func delete<Model: PersistentModel>(_ type: Model.Type, where matches: (Model) -> Bool) throws {
        try elsewhere(container) { other in try other.all(type).filter(matches).forEach(other.delete) }
    }

    private func names(_ routine: Routine) -> [String] { routine.orderedExercises.map(\.exerciseName) }

    private func weights(_ exercises: [RoutineExercise]) -> [Double?] {
        exercises.flatMap(\.orderedSets).map(\.weightKilograms)
    }

    @Test func aDeletedModelIsNoticed() throws {
        let routine = try routine()
        let exercises = routine.orderedExercises
        #expect(!routine.wasDeleted)
        try delete(Routine.self) { _ in true }
        #expect(routine.wasDeleted)
        #expect(exercises.allSatisfy { $0.wasDeleted })
    }

    @Test func childrenOfADeletedModelAreNotRead() throws {
        let routine = try routine()
        try delete(Routine.self) { _ in true }
        #expect(names(routine).isEmpty)
    }

    /// Read before and after, as a screen does that is drawn again.
    @Test func aDeletedChildIsLeftOut() throws {
        let routine = try routine()
        #expect(weights(routine.orderedExercises) == [10, 20, 10, 20, 10, 20])
        try delete(RoutineExercise.self) { $0.exerciseID == "e1" }
        #expect(names(routine) == ["E0", "E2"])
        #expect(weights(routine.orderedExercises) == [10, 20, 10, 20])
    }

    @Test func aDeletedGrandchildIsLeftOut() throws {
        let exercises = try routine().orderedExercises
        try delete(RoutineSet.self) { $0.weightKilograms == 10 }
        #expect(weights(exercises) == [20, 20, 20])
    }

    /// A row can hold a child after its deletion, without ever having read what is below it.
    @Test func setsOfADeletedChildAreNotRead() throws {
        let exercises = try routine().orderedExercises
        try delete(RoutineExercise.self) { _ in true }
        #expect(weights(exercises).isEmpty)
    }

    @Test func aChangeMadeElsewhereIsRead() throws {
        let routine = try routine()
        #expect(weights(routine.orderedExercises) == [10, 20, 10, 20, 10, 20])
        try elsewhere(container) { other in
            for set in try other.all(RoutineSet.self) { set.weightKilograms = 30 }
        }
        #expect(weights(routine.orderedExercises) == [30, 30, 30, 30, 30, 30])
    }

    /// A batch delete, as for removing all of one type, saves no context. It needs a store on disk.
    @Test func aBatchDeleteIsNoticed() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let container = try ChalkStore.container(at: url)
        try elsewhere(container) {
            let routine = Routine(name: "Push")
            $0.insert(routine)
            routine.append(RoutineExercise(exerciseID: "Plank", exerciseName: "Plank"))
        }
        let routine = try #require(try container.mainContext.all(Routine.self).first)
        let exercises = routine.orderedExercises
        try elsewhere(container) { try $0.delete(model: Routine.self) }
        #expect(routine.wasDeleted)
        #expect(names(routine).isEmpty)
        // A row that still holds one can go on reading it.
        #expect(exercises.map(\.exerciseName) == ["Plank"])
        #expect(exercises.flatMap(\.orderedSets).isEmpty)
    }

    /// A change that could not be saved stays in memory, and reading the children must keep it.
    @Test func unsavedChangesStay() throws {
        let routine = try routine()
        let first = try #require(routine.orderedExercises.first)
        first.exerciseName = "Renamed"
        routine.append(RoutineExercise(exerciseID: "e3", exerciseName: "E3", sortIndex: 3))
        context.delete(routine.orderedExercises[1])
        #expect(names(routine) == ["Renamed", "E2", "E3"])
    }

    @Test func aModelThatWasNeverInsertedKeepsItsChildren() {
        let routine = Routine(name: "Draft")
        routine.append(RoutineExercise(exerciseID: "Plank", exerciseName: "Plank"))
        #expect(!routine.wasDeleted)
        #expect(names(routine) == ["Plank"])
    }
}

/// A reader with a context of its own, while another one deletes. It needs the store on disk and a deletion halfway,
/// so the history is read, deleted and then looked at.
@MainActor @Suite struct DeletedWhileReadingTests {
    @Test func whatAReaderHoldsStaysReadable() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let container = try ChalkStore.container(at: url)
        try elsewhere(container) {
            let workout = Workout(title: "Push", startedAt: .now, endedAt: .now)
            $0.insert(workout)
            let exercise = WorkoutExercise(exerciseID: "Plank", exerciseName: "Plank")
            workout.append(exercise)
            exercise.append(WorkoutSet(sortIndex: 0, reps: 5, completedAt: .now))
        }
        let read = try ModelContext(container).readingFinishedEntries(of: ["Plank"]) { entries in
            try elsewhere(container) { try $0.all(Workout.self).forEach($0.delete) }
            return entries.map { "\($0.workout.title) \($0.entry.orderedSets.map { $0.reps ?? 0 })" }
        }
        #expect(read == ["Push [5]"])
    }
}
