import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// With sync the store holds the workouts in progress of all the user's devices. Each takes only its own.
@MainActor @Suite struct ActiveWorkoutSyncTests {
    let container: ModelContainer
    let device = DeviceDefaults()
    let told = Told()
    let now = Date.now
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    init() throws {
        container = try ChalkStore.inMemory()
    }

    /// A launch of the app on this device.
    private func launch() throws -> WorkoutSessionStore {
        let store = try WorkoutSessionStore(context: container.mainContext, defaults: device.defaults)
        store.add(observer: told)
        return store
    }

    /// Another device's workout in progress arrives, newer than any here.
    private func arrive(_ title: String = "Theirs") throws {
        try elsewhere(container) { insertWorkout(title, startedAt: now.addingTimeInterval(1000), into: $0) }
    }

    private func change(_ id: UUID, _ change: (Workout, ModelContext) -> Void) throws {
        try elsewhere(container) { context in
            for workout in try context.all(Workout.self) where workout.id == id { change(workout, context) }
        }
    }

    private func stored(_ id: UUID) throws -> Workout? {
        try ModelContext(container).all(Workout.self).first { $0.id == id }
    }

    @Test func anotherDevicesWorkoutIsNotTakenOver() throws {
        let store = try launch()
        try arrive()
        try store.reload()
        #expect(store.active == nil)
        #expect(try launch().active == nil)
        try store.startEmpty(title: "Mine")
        #expect(try launch().active?.title == "Mine")
    }

    @Test func theFirstLaunchAdoptsTheWorkoutInProgressAndKeepsIt() throws {
        try elsewhere(container) { insertWorkout("Mine", startedAt: now, into: $0) }
        #expect(try launch().active?.title == "Mine")
        try arrive()
        #expect(try launch().active?.title == "Mine")
    }

    @Test func withoutDefaultsTheNewestUnfinishedOneCounts() throws {
        let store = try WorkoutSessionStore(context: container.mainContext)
        try store.startEmpty(title: "Mine")
        try arrive()
        try store.reload()
        #expect(store.active?.title == "Theirs")
    }

    @Test func theWorkoutIsRememberedBeforeItIsSaved() throws {
        var rememberedAtSave: String?
        let store = try WorkoutSessionStore(context: container.mainContext, defaults: device.defaults) {
            rememberedAtSave = device.defaults.string(forKey: "activeWorkoutID")
            try $0.save()
        }
        let workout = try store.startEmpty()
        #expect(rememberedAtSave == workout.id.uuidString)
    }

    @Test(arguments: [true, false])
    func afterFinishingOrDiscardingNoOtherWorkoutIsTakenOver(finishes: Bool) throws {
        let store = try launch()
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        try store.setCompleted(true, exercise.orderedSets[0])
        try arrive()
        if finishes { try store.finish() } else { try store.discard() }
        #expect(store.active == nil)
        try store.reload()
        #expect(store.active == nil)
        #expect(try launch().active == nil)
    }

    @Test func aFinishThatCouldNotBeSavedIsInProgressAgainAfterARelaunch() throws {
        var isFull = false
        let store = try WorkoutSessionStore(context: container.mainContext, defaults: device.defaults) {
            if isFull { throw CocoaError(.fileWriteOutOfSpace) }
            try $0.save()
        }
        let workout = try store.startEmpty(title: "Mine")
        let exercise = try store.addExercise(squat, to: workout)
        try store.setCompleted(true, exercise.orderedSets[0])
        isFull = true
        #expect(throws: SaveError.self) { try store.finish() }
        try store.reload()
        #expect(store.active == nil)
        // The app is closed before the disk has room again: a new context sees only what was stored.
        let relaunched = try WorkoutSessionStore(context: ModelContext(container), defaults: device.defaults)
        #expect(relaunched.active?.title == "Mine")
    }

    /// Reading a model anew before writing to it must not take one that was never stored for a deleted one.
    @Test func aWorkoutThatWasNeverStoredCanStillBeLogged() throws {
        var isFull = true
        let store = try WorkoutSessionStore(context: container.mainContext, defaults: device.defaults) {
            if isFull { throw CocoaError(.fileWriteOutOfSpace) }
            try $0.save()
        }
        #expect(throws: SaveError.self) { try store.startEmpty(title: "Mine") }
        let workout = try #require(store.active)
        #expect(throws: SaveError.self) { try store.addExercise(squat, to: workout) }
        let exercise = workout.orderedExercises[0]
        #expect(throws: SaveError.self) { try store.addSet(to: exercise) }
        #expect(throws: SaveError.self) { try store.setCompleted(true, exercise.orderedSets[0]) }
        try store.reload()
        #expect(store.active === workout)
        isFull = false
        #expect(try store.finish().completedSets.count == 1)
        #expect(try stored(workout.id)?.endedAt != nil)
    }

    @Test func aWorkoutEndedElsewhereStopsBeingActive() throws {
        let store = try launch()
        let id = try store.startEmpty(title: "Mine").id
        try arrive()
        try change(id) { workout, _ in workout.endedAt = now }
        try store.reload()
        #expect(store.active == nil)
        #expect(told.events.last == "discard \(id)")
        #expect(try stored(id)?.endedAt != nil)
    }

    @Test func aWorkoutDeletedElsewhereStopsBeingActive() throws {
        let store = try launch()
        let id = try store.startEmpty(title: "Mine").id
        try change(id) { $1.delete($0) }
        try store.reload()
        #expect(store.active == nil)
        #expect(told.events.last == "discard \(id)")
    }

    @Test func aChangeMadeElsewhereShowsAfterAReload() throws {
        let store = try launch()
        let id = try store.startEmpty(title: "Mine").id
        try change(id) { workout, _ in workout.title = "Renamed" }
        try store.reload()
        #expect(store.active?.title == "Renamed")
        #expect(store.active?.id == id)
    }

    @Test func writingBeforeAReloadDoesNotUndoAChangeFromElsewhere() throws {
        let store = try launch()
        let workout = try store.startEmpty(title: "Mine")
        let ended = now.addingTimeInterval(5)
        try change(workout.id) { other, _ in other.endedAt = ended }
        try store.edit(workout) { $0.notes = "Heavy" }
        let after = try #require(try stored(workout.id))
        #expect(after.endedAt == ended)
        #expect(after.notes == "Heavy")
    }

    @Test(arguments: ["finish", "discard", "adjust"])
    func endingOrAdjustingAWorkoutEndedElsewhereLeavesItInHistory(action: String) throws {
        let store = try launch()
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        try store.setCompleted(true, exercise.orderedSets[0])
        let id = workout.id
        let ended = now.addingTimeInterval(5)
        try change(id) { other, _ in other.endedAt = ended }
        #expect(throws: SessionError.noActiveWorkout) {
            switch action {
            case "finish": try store.finish()
            case "discard": try store.discard()
            default: try store.adjust(isLighter: true, minutes: nil)
            }
        }
        #expect(store.active == nil)
        #expect(try stored(id)?.endedAt == ended)
        #expect(try ModelContext(container).all(WorkoutSet.self).count == 1)
    }

    /// The held workout's exercises and sets were never read, which is when reading them would crash.
    private func heldThenDeleted() throws -> (WorkoutSessionStore, Workout) {
        try elsewhere(container) { insertWorkout("Mine", startedAt: now, into: $0) }
        let store = try launch()
        let workout = try #require(store.active)
        try change(workout.id) { $1.delete($0) }
        return (store, workout)
    }

    @Test(arguments: ["edit", "finish", "addExercise", "adjust", "startRepeat", "reorder", "restoreSet"])
    func aWorkoutDeletedElsewhereIsNotWrittenTo(action: String) throws {
        let (store, workout) = try heldThenDeleted()
        #expect(throws: SessionError.deleted) {
            switch action {
            case "edit": try store.edit(workout) { $0.title = "Back" }
            case "finish": try store.finish()
            case "addExercise": try store.addExercise(squat, to: workout)
            case "adjust": try store.adjust(isLighter: true, minutes: nil)
            case "startRepeat":
                try store.discard()
                try store.startRepeat(of: workout)
            case "reorder": try store.reorderExercises(in: workout, to: [])
            default: try store.restoreRemovedSet(UUID(), in: workout)
            }
        }
        #expect(try ModelContext(container).all(Workout.self).isEmpty)
    }

    @Test(arguments: ["discard", "delete", "health"])
    func whatNeedsNoWorkoutIsQuietAboutADeletedOne(action: String) throws {
        let (store, workout) = try heldThenDeleted()
        switch action {
        case "discard": try store.discard()
        case "delete": try store.delete(workout)
        default:
            try store.setHealthKitID(UUID(), for: workout)
            try store.setHealthRecorder(.watch, for: workout)
        }
        try store.reload()
        #expect(store.active == nil)
        #expect(told.events.last?.hasPrefix("discard") == true)
        #expect(try ModelContext(container).all(Workout.self).isEmpty)
    }

    @Test func aSetOrExerciseDeletedElsewhereIsNotWrittenTo() throws {
        let store = try launch()
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        let set = exercise.orderedSets[0]
        try change(workout.id) { $1.delete($0) }
        #expect(throws: SessionError.deleted) { try store.setCompleted(true, set) }
        #expect(throws: SessionError.deleted) { try store.addSet(to: exercise) }
        try store.remove(set)
        try store.remove(exercise)
        try store.setSteady(true, for: exercise)
        try store.replaceExercise(exercise, with: ExerciseCatalog.bundled["Pullups"]!)
        #expect(try ModelContext(container).all(SteadinessAnswer.self).isEmpty)
        #expect(try ModelContext(container).all(WorkoutExercise.self).isEmpty)
    }

    @Test func deletingAnotherUnfinishedWorkoutKeepsThisDevicesOwn() throws {
        let store = try launch()
        try store.startEmpty(title: "Mine")
        try arrive()
        let theirs = try #require(
            try container.mainContext.all(Workout.self).first { $0.title == "Theirs" })
        try store.delete(theirs)
        #expect(store.active?.title == "Mine")
        #expect(try ModelContext(container).all(Workout.self).map(\.title) == ["Mine"])
    }

    @Test func aSecondCopyOfTheActiveWorkoutDoesNotReplaceTheOneHeld() throws {
        let store = try launch()
        let workout = try store.startEmpty(title: "Mine")
        try elsewhere(container) { insertWorkout("Copy", startedAt: now, id: workout.id, into: $0) }
        try store.reload()
        #expect(store.active === workout)
    }

    @Test(arguments: [RestoreMode.merge, .replace])
    func aRestoredWorkoutInProgressCanBeTakenOn(mode: RestoreMode) async throws {
        let other = try TestStore()
        let source = ModelContext(other.container)
        insertWorkout("Restored", startedAt: now, into: source)
        try source.save()
        let backup = try await other.transfer.backup()

        let store = try launch()
        let folder = FileManager.default.temporaryDirectory.appending(path: "chalk-tests-\(UUID())")
        let transfer = TransferStore(container: container, safetyCopies: SafetyCopies(folder: folder))
        let result = try await transfer.restore(backup, mode: mode)
        #expect(result.activeWorkoutID == backup.workouts[0].id)
        try store.reload()
        #expect(store.active == nil)
        try store.reload(adopting: result.activeWorkoutID)
        #expect(store.active?.title == "Restored")
        #expect(try launch().active?.title == "Restored")
    }

    @Test func adoptingIsIgnoredWhileAWorkoutIsActive() throws {
        let store = try launch()
        try store.startEmpty(title: "Mine")
        try arrive()
        let theirs = try #require(try ModelContext(container).all(Workout.self).first { $0.title == "Theirs" })
        try store.reload(adopting: theirs.id)
        #expect(store.active?.title == "Mine")
    }
}
