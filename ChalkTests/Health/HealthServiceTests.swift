@testable import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct HealthServiceTests {
    let container: ModelContainer
    let session: WorkoutSessionStore
    let settings: AppSettings
    let defaults = UserDefaults(suiteName: "chalk.tests.\(UUID())")!
    let store = FakeHealthStore()
    let health: HealthService
    let storage = Storage()

    /// Makes saving to disk fail, as with no free space.
    @MainActor final class Storage {
        var isFull = false
        func save(_ context: ModelContext) throws {
            if isFull { throw FakeHealthStore.Failure() }
            try context.save()
        }
    }

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext, save: storage.save)
        settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        settings.savesToHealth = true
        health = HealthService(session: session, settings: settings, store: store, defaults: defaults)
        session.add(observer: health)
    }

    @discardableResult
    func finishWorkout(_ title: String = "Legs", recorder: HealthRecorder = .phone) throws -> Workout {
        let workout = try session.startEmpty(title: title, at: .now.addingTimeInterval(-600))
        let squat = try #require(ExerciseCatalog.bundled["Barbell_Squat"])
        let exercise = try session.addExercise(squat, to: workout)
        try session.setCompleted(true, try #require(exercise.orderedSets.first))
        if recorder != .phone { try session.setHealthRecorder(recorder, for: workout) }
        return try session.finish()
    }

    /// A finished workout that arrived without any event, as an import does.
    func importWorkout(_ title: String, startedAt: Date = .now.addingTimeInterval(-9_000)) throws -> Workout {
        let workout = Workout(title: title, startedAt: startedAt, endedAt: startedAt.addingTimeInterval(60))
        session.context.insert(workout)
        try session.context.save()
        return workout
    }

    // MARK: Exactly once

    @Test func finishingWritesOneSample() async throws {
        let workout = try finishWorkout()
        health.export(workout)
        await health.finishWork()
        health.export(workout)
        await health.finishWork()
        let sample = try #require(store.stored.first)
        #expect(store.stored.count == 1 && store.saveAttempts == 1)
        #expect(sample.content.title == "Legs")
        #expect(sample.content.start == workout.startedAt && sample.content.end == workout.endedAt)
        #expect(workout.healthKitID == sample.id)
        #expect(health.waitingCount == 0)
    }

    @Test func writesNothingWhenOffOrRecordedByTheWatch() async throws {
        try finishWorkout(recorder: .watch)
        settings.savesToHealth = false
        try finishWorkout()
        await health.finishWork()
        #expect(store.saveAttempts == 0 && health.waitingCount == 0)
    }

    @Test func watchFallbackWritesOnce() async throws {
        let workout = try finishWorkout(recorder: .watch)
        try session.setHealthRecorder(.phone, for: workout)
        health.export(workout)
        await health.finishWork()
        #expect(store.stored.count == 1)
    }

    // MARK: Editing and deleting

    @Test func editSavesTheNewSampleBeforeDeletingTheOld() async throws {
        let workout = try finishWorkout("Old")
        await health.finishWork()
        let first = try #require(store.stored.first)
        try session.edit(workout) { $0.title = "New" }
        await health.finishWork()
        #expect(store.log == ["save Old", "save New", "delete Old"])
        #expect(store.stored.count == 1)
        #expect(store.stored[0].version > first.version)
        #expect(workout.healthKitID == store.stored[0].id)
    }

    @Test func failedEditKeepsTheOldSample() async throws {
        let workout = try finishWorkout("Old")
        await health.finishWork()
        store.saveError = FakeHealthStore.Failure()
        try session.edit(workout) { $0.title = "New" }
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["Old"])
        #expect(workout.healthKitID == store.stored[0].id)
        #expect(health.lastProblem != nil)
        store.saveError = nil
        health.retryWaiting()
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["New"])
        #expect(health.lastProblem == nil)
    }

    @Test func editingOnlySetsWritesNothing() async throws {
        let workout = try finishWorkout()
        await health.finishWork()
        try session.edit(workout) { $0.completedSets.first?.reps = 5 }
        await health.finishWork()
        #expect(store.saveAttempts == 1 && store.stored.count == 1)
    }

    @Test func failedCleanupDoesNotSaveAgain() async throws {
        let workout = try finishWorkout("Old")
        await health.finishWork()
        store.deleteError = FakeHealthStore.Failure()
        try session.edit(workout) { $0.title = "New" }
        await health.finishWork()
        #expect(store.stored.count == 2 && health.waitingCount == 1)
        store.deleteError = nil
        health.retryWaiting()
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["New"])
        #expect(store.saveAttempts == 2)
    }

    @Test func deletingRemovesOnlyThatSampleEvenWhenOff() async throws {
        let first = try finishWorkout("First")
        try finishWorkout("Second")
        await health.finishWork()
        settings.savesToHealth = false
        try session.delete(first)
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["Second"])
    }

    @Test func editWhileOffIsWrittenOnceSavingIsOnAgain() async throws {
        let workout = try finishWorkout("Old")
        await health.finishWork()
        settings.savesToHealth = false
        try session.edit(workout) { $0.title = "New" }
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["Old"])
        try await health.turnOnSaving()
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["New"])
    }

    @Test func turningOffDuringAnEditKeepsTheEditWaiting() async throws {
        let workout = try finishWorkout("Old")
        await health.finishWork()
        store.duringLookup = { [settings] in settings.savesToHealth = false }
        try session.edit(workout) { $0.title = "New" }
        await health.finishWork()
        #expect(store.saveAttempts == 1 && health.waitingCount == 1)
    }

    @Test func importedWorkoutsAreLeftAlone() async throws {
        let imported = try importWorkout("Imported")
        try session.edit(imported) { $0.title = "Renamed" }
        try session.delete(imported)
        await health.finishWork()
        #expect(store.log.isEmpty && health.waitingCount == 0)
    }

    // MARK: Overlapping events

    @Test func finishEditDeleteInOneGoLeavesNothing() async throws {
        let workout = try finishWorkout()
        try session.edit(workout) { $0.title = "Edited" }
        try session.delete(workout)
        await health.finishWork()
        #expect(store.stored.isEmpty && health.waitingCount == 0)
    }

    @Test(arguments: [true, false]) func editDuringSaveIsNotLost(beforeSampleExists: Bool) async throws {
        let workout = try finishWorkout("Old")
        let edit = { [session] in try! session.edit(workout) { $0.title = "New" } }
        if beforeSampleExists { store.duringSave = edit } else { store.afterSaving = edit }
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["New"])
        #expect(workout.healthKitID == store.stored.first?.id)
    }

    @Test(arguments: [true, false]) func deleteDuringSaveRemovesTheSample(beforeSampleExists: Bool) async throws {
        let workout = try finishWorkout()
        let delete = { [session] in try! session.delete(workout) }
        if beforeSampleExists { store.duringSave = delete } else { store.afterSaving = delete }
        await health.finishWork()
        #expect(store.saveAttempts == 1)
        #expect(store.stored.isEmpty && health.waitingCount == 0)
    }

    // MARK: Retrying

    @Test func retriesStopAfterTheLimitUntilTheUserAsks() async throws {
        store.saveError = FakeHealthStore.Failure()
        try finishWorkout()
        for _ in 0..<10 {
            await health.finishWork()
            health.retryWaiting()
        }
        await health.finishWork()
        #expect(store.saveAttempts == HealthService.maximumFailures)
        store.saveError = nil
        health.retryNow()
        await health.finishWork()
        #expect(store.stored.count == 1 && health.waitingCount == 0)
    }

    @Test func lockedDeviceDoesNotUseUpAttempts() async throws {
        store.saveError = HealthError.locked
        try finishWorkout()
        for _ in 0..<10 {
            await health.finishWork()
            health.retryWaiting()
        }
        await health.finishWork()
        store.saveError = nil
        health.retryWaiting()
        await health.finishWork()
        #expect(store.stored.count == 1)
    }

    @Test func waitingChangesSurviveRelaunch() async throws {
        let deleted = try finishWorkout("Deleted")
        await health.finishWork()
        store.saveError = FakeHealthStore.Failure()
        store.deleteError = FakeHealthStore.Failure()
        try finishWorkout("Unsaved")
        try session.delete(deleted)
        await health.finishWork()
        #expect(store.stored.map(\.content.title) == ["Deleted"])

        store.saveError = nil
        store.deleteError = nil
        let relaunched = HealthService(session: session, settings: settings, store: store, defaults: defaults)
        #expect(relaunched.waitingCount == 2)
        relaunched.retryWaiting()
        await relaunched.finishWork()
        #expect(store.stored.map(\.content.title) == ["Unsaved"])
    }

    @Test func sampleSavedBeforeACrashIsAdopted() async throws {
        let workout = try finishWorkout()
        await health.finishWork()
        try session.setHealthKitID(nil, for: workout)
        health.export(workout)
        await health.finishWork()
        #expect(store.saveAttempts == 1 && workout.healthKitID == store.stored.first?.id)
    }

    @Test func withoutPermissionChangesWait() async throws {
        store.writeAccess = .denied
        try finishWorkout()
        await health.finishWork()
        #expect(store.saveAttempts == 0 && health.waitingCount == 1)
        store.writeAccess = .authorized
        health.retryWaiting()
        await health.finishWork()
        #expect(store.stored.count == 1)
    }

    // MARK: Health that does not answer

    @Test func slowHealthHoldsNothingUp() async throws {
        store.getStuck()
        let workout = try finishWorkout()
        let refresh = Task { await health.refresh() }
        await store.waitForQuestions(2)
        #expect(health.access == nil && health.unsavedCount == 1 && health.waitingCount == 1)
        #expect(store.saveAttempts == 0)

        store.recover()
        await refresh.value
        await health.finishWork()
        #expect(health.access == .authorized && health.unsavedCount == 0 && health.waitingCount == 0)
        #expect(workout.healthKitID == store.stored.first?.id && store.saveAttempts == 1)
    }

    @Test func deletingWhileHealthDoesNotAnswerSavesNothing() async throws {
        store.getStuck()
        let workout = try finishWorkout()
        await store.waitForQuestions(1)
        try session.delete(workout)
        store.recover()
        await health.finishWork()
        #expect(store.saveAttempts == 0 && health.waitingCount == 0)
    }

    /// The sample's ID was lost, and the workout is deleted before Health says whether Chalk has permission.
    @Test func sampleWithoutAnIDIsDeletedOnceHealthAnswers() async throws {
        let workout = try finishWorkout()
        await health.finishWork()
        try session.setHealthKitID(nil, for: workout)
        let relaunched = HealthService(session: session, settings: settings, store: store, defaults: defaults)
        // Not through the session, which would also tell the service that already has permission.
        let id = workout.id
        session.context.delete(workout)
        try session.context.save()
        store.getStuck()
        relaunched.finishedWorkoutDidDelete(id: id, healthKitID: nil)
        await store.waitForQuestions(1)
        #expect(store.stored.count == 1)
        store.recover()
        for _ in 0..<1_000 where !store.stored.isEmpty { await Task.yield() }
        #expect(store.stored.isEmpty)
    }

    // MARK: Storage that fails

    @Test func nothingReachesHealthBeforeTheWorkoutIsStored() async throws {
        let workout = try session.startEmpty(title: "Legs", at: .now.addingTimeInterval(-600))
        let squat = try #require(ExerciseCatalog.bundled["Barbell_Squat"])
        let exercise = try session.addExercise(squat, to: workout)
        try session.setCompleted(true, try #require(exercise.orderedSets.first))
        storage.isFull = true
        #expect(throws: SaveError.self) { try session.finish() }
        for _ in 0..<10 {
            await health.finishWork()
            health.retryWaiting()
        }
        await health.finishWork()
        #expect(store.saveAttempts == 0 && health.waitingCount == 1 && health.lastProblem != nil)
        storage.isFull = false
        health.retryWaiting()
        await health.finishWork()
        #expect(store.stored.count == 1 && health.waitingCount == 0)
    }

    @Test func failingToStoreTheIDDoesNotSaveTwice() async throws {
        store.afterSaving = { [storage] in storage.isFull = true }
        let workout = try finishWorkout()
        await health.finishWork()
        #expect(workout.healthKitID == store.stored.first?.id)
        #expect(health.waitingCount == 1)
        health.retryWaiting()
        await health.finishWork()
        storage.isFull = false
        health.retryWaiting()
        await health.finishWork()
        #expect(store.saveAttempts == 1 && store.stored.count == 1)
        #expect(health.waitingCount == 0 && !session.context.hasChanges)
    }

    @Test func lostIDIsFoundAgainAfterRelaunch() async throws {
        store.afterSaving = { [storage] in storage.isFull = true }
        try finishWorkout()
        await health.finishWork()

        // A new context reads only what was stored, as after a relaunch.
        let context = ModelContext(container)
        let session = try WorkoutSessionStore(context: context)
        let workout = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        #expect(workout.healthKitID == nil)
        let relaunched = HealthService(session: session, settings: settings, store: store, defaults: defaults)
        relaunched.retryWaiting()
        await relaunched.finishWork()
        #expect(store.saveAttempts == 1 && workout.healthKitID == store.stored.first?.id)
    }

    @Test func deletingAWorkoutWithALostIDRemovesItsSample() async throws {
        let workout = try finishWorkout()
        await health.finishWork()
        try session.setHealthKitID(nil, for: workout)
        try session.delete(workout)
        await health.finishWork()
        #expect(store.stored.isEmpty)
    }

    @Test func deletionThatWasNeverStoredKeepsTheSample() async throws {
        let workout = try finishWorkout()
        await health.finishWork()
        storage.isFull = true
        #expect(throws: SaveError.self) { try session.delete(workout) }
        await health.finishWork()
        #expect(store.stored.count == 1 && health.waitingCount == 1)

        let session = try WorkoutSessionStore(context: ModelContext(container))
        let relaunched = HealthService(session: session, settings: settings, store: store, defaults: defaults)
        relaunched.retryWaiting()
        await relaunched.finishWork()
        #expect(store.stored.count == 1 && store.saveAttempts == 1 && relaunched.waitingCount == 0)
    }

    // MARK: Permission and past workouts

    @Test func savingTurnsOnOnlyWithPermission() async throws {
        settings.savesToHealth = false
        store.writeAccess = .notDetermined
        store.accessAfterAsking = .denied
        #expect(try await health.turnOnSaving() == false)
        #expect(!settings.savesToHealth && health.access == .denied)
        store.accessAfterAsking = .authorized
        #expect(try await health.turnOnSaving())
        #expect(settings.savesToHealth)
    }

    @Test func unavailableHealthDoesNothing() async throws {
        store.isAvailable = false
        try finishWorkout()
        await health.finishWork()
        #expect(store.saveAttempts == 0 && health.waitingCount == 0)
        #expect(try await health.latestBodyWeight() == nil)
    }

    @Test func pastWorkoutsAreSavedOnceWhenAsked() async throws {
        let watch = try importWorkout("Watch")
        try session.setHealthRecorder(.watch, for: watch)
        _ = try importWorkout("Newer", startedAt: .now.addingTimeInterval(-5_000))
        _ = try importWorkout("Older", startedAt: .now.addingTimeInterval(-50_000))
        await health.refresh()
        #expect(health.unsavedCount == 2)
        await health.savePastWorkouts()
        #expect(health.backfill == .init(total: 2, saved: 2, failed: 0, isRunning: false))
        await health.savePastWorkouts()
        #expect(store.log == ["save Older", "save Newer"])
        #expect(health.unsavedCount == 0)
    }

    @Test func pastWorkoutsReportFailures() async throws {
        _ = try importWorkout("One")
        store.saveError = FakeHealthStore.Failure()
        await health.savePastWorkouts()
        #expect(health.backfill == .init(total: 1, saved: 0, failed: 1, isRunning: false))
        #expect(health.lastProblem != nil && health.unsavedCount == 1)
        store.saveError = nil
        health.retryNow()
        await health.finishWork()
        #expect(health.backfill == nil && health.unsavedCount == 0)
    }

    @Test func workoutDeletedDuringBackfillIsNotCounted() async throws {
        _ = try importWorkout("Older", startedAt: .now.addingTimeInterval(-50_000))
        let deleted = try importWorkout("Newer")
        store.duringSave = { [session] in try! session.delete(deleted) }
        await health.savePastWorkouts()
        #expect(health.backfill == .init(total: 1, saved: 1, failed: 0, isRunning: false))
        #expect(store.stored.map(\.content.title) == ["Older"])
    }

    // MARK: Body weight

    @Test func bodyWeightIsTheClosestInTime() async throws {
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        store.weights = [
            BodyWeight(date: day.addingTimeInterval(-500), kilograms: 80),
            BodyWeight(date: day.addingTimeInterval(100), kilograms: 81),
            BodyWeight(date: day.addingTimeInterval(9_000), kilograms: 82),
        ]
        #expect(try await health.bodyWeight(closestTo: day) == 81)
        #expect(try await health.bodyWeight(closestTo: day.addingTimeInterval(-300)) == 80)
        #expect(try await health.bodyWeight(closestTo: day.addingTimeInterval(99_000)) == 82)
        #expect(try await health.latestBodyWeight() == 82)
    }
}
