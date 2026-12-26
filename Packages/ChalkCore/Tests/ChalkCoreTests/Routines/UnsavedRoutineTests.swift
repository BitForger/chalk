import Foundation
import Testing
@testable import ChalkCore

@Suite struct UnsavedRoutineTests {
    private let folder = URL.temporaryDirectory.appending(path: "UnsavedRoutineTests \(UUID())")
    private var store: UnsavedRoutineStore { UnsavedRoutineStore(folder: folder) }

    private func draft(_ name: String) -> RoutineDraft {
        var draft = RoutineDraft()
        draft.name = name
        draft.add(ExerciseDefinition(id: "a", name: "A", tracking: .duration))
        draft.add(ExerciseDefinition(id: "b", name: "B"))
        draft.supersetWithNext(draft.exercises[0].id)
        return draft
    }

    @Test func everythingComesBack() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var draft = draft("Pull Day")
        draft.notes = "Slow"
        var exercise = draft.exercises[1]
        exercise.usesRepRange = true
        exercise.notes = "Pause"
        exercise.sets[0].kind = .warmUp
        exercise.sets[0].weightKilograms = 61.23496995
        (exercise.sets[0].repsLower, exercise.sets[0].repsUpper) = (8, 12)
        draft.update(exercise)

        let unsaved = UnsavedRoutine(source: .new, draft: draft, pickedIDs: ["c", "d"])
        try store.save(unsaved)
        #expect(store.load(.new) == unsaved)
        #expect(store.newest() == unsaved)
    }

    @Test func eachSourceHasItsOwn() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = UUID()
        try store.save(UnsavedRoutine(source: .new, draft: draft("New")))
        try store.save(UnsavedRoutine(source: .routine(id), draft: draft("Edited")))
        try store.save(UnsavedRoutine(source: .workout(id), draft: draft("Workout")))
        #expect(store.load(.new)?.draft.name == "New")
        #expect(store.load(.routine(id))?.draft.name == "Edited")
        #expect(store.load(.workout(id))?.draft.name == "Workout")

        store.remove(.routine(id))
        #expect(store.load(.routine(id)) == nil)
        #expect(store.load(.new) != nil)
    }

    @Test func missingOrDamagedFilesAreNoDraft() throws {
        #expect(store.newest() == nil)
        #expect(store.load(.new) == nil)
        store.remove(.new)

        defer { try? FileManager.default.removeItem(at: folder) }
        try store.save(UnsavedRoutine(source: .new, draft: draft("New")))
        try Data("{".utf8).write(to: folder.appending(path: "New.json"))
        #expect(store.load(.new) == nil)
        #expect(store.newest() == nil)
    }
}
