import Foundation
import SwiftData
import Testing
@testable import Chalk
@testable import ChalkCore

@MainActor @Suite struct WatchServiceTests {
    let container: ModelContainer
    let session: WorkoutSessionStore
    let settings: AppSettings
    let restTimer: RestTimer
    let service: WatchService
    let defaults = UserDefaults(suiteName: "chalk.tests.\(UUID())")!
    var watch = WatchOutbox()

    init() throws {
        container = try ChalkStore.inMemory()
        try SampleData.fill(container.mainContext)
        session = try WorkoutSessionStore(context: container.mainContext)
        settings = AppSettings(defaults: defaults)
        settings.weightUnit = .kilograms
        settings.savesToHealth = true
        restTimer = RestTimer(defaults: defaults)
        service = WatchService(
            session: session, library: try ExerciseLibrary(context: container.mainContext), restTimer: restTimer,
            settings: settings, health: HealthService(session: session, settings: settings), defaults: defaults)
        session.add(observer: restTimer)
        session.add(observer: service)
    }

    private func startWorkout(at date: Date = .now.addingTimeInterval(-600)) throws -> Workout {
        settings.usesWatch = true
        return try session.start(#require(try container.mainContext.fetch(FetchDescriptor<Routine>()).first), at: date)
    }

    private func firstSet(_ workout: Workout) throws -> WorkoutSet {
        try #require(workout.orderedExercises.first?.orderedSets.first)
    }

    private func failure() throws -> String? { try service.currentState().failures.last?.message }

    @Test mutating func completesASetOnceAndStartsRest() throws {
        let workout = try startWorkout()
        let set = try firstSet(workout)
        let shown = try #require(try service.currentState().workout?.set(set.id))
        #expect(shown.previous?.weightKilograms != nil)

        var values = shown.suggested
        values.weightKilograms = 90
        let time = Date.now.addingTimeInterval(-30)
        watch.add(.completeSet(set.id, SetChange(from: shown.values, to: values), isCompleted: true),
                  workoutID: workout.id, at: time)
        service.receive(watch.pending)
        #expect(set.weightKilograms == 90)
        #expect(set.reps == values.reps)
        #expect(set.completedAt == time)
        #expect(restTimer.endDate == time.addingTimeInterval(settings.defaultRestSeconds))

        // The user corrects it on the phone, then the same command arrives again.
        try session.edit(workout) { _ in set.weightKilograms = 95 }
        restTimer.stop()
        service.receive(watch.pending)
        #expect(set.weightKilograms == 95)
        #expect(!restTimer.isRunning())
        #expect(watch.acknowledge(try service.currentState()).isEmpty)
        #expect(watch.pending.isEmpty)
    }

    @Test mutating func lateCommandsDoNoHarm() throws {
        let workout = try startWorkout()
        let set = try firstSet(workout)
        let old = Date.now.addingTimeInterval(-300)
        watch.add(.skipRest, workoutID: workout.id, at: old)
        watch.add(.startRest(seconds: 60), workoutID: workout.id, at: old)
        watch.add(.discard, workoutID: workout.id, at: old)
        try session.setCompleted(true, set)
        restTimer.start(seconds: 90)
        service.receive(watch.pending)
        #expect(session.active === workout)
        #expect(restTimer.duration == 90)
        #expect(try failure() == WatchCommandError.workoutContinued.errorDescription)
    }

    /// Shortening a rest must not make it look like it started before the watch skipped the one before.
    @Test mutating func lateSkipLeavesAShortenedRestAlone() throws {
        let workout = try startWorkout()
        restTimer.start(seconds: 90)
        restTimer.adjust(by: -15)
        watch.add(.skipRest, workoutID: workout.id, at: .now.addingTimeInterval(-10))
        service.receive(watch.pending)
        #expect(restTimer.isRunning())
        watch.add(.skipRest, workoutID: workout.id)
        service.receive(watch.pending)
        #expect(!restTimer.isRunning())
    }

    @Test mutating func reportsWhatItCannotDo() throws {
        let workout = try startWorkout()
        let set = try firstSet(workout)
        let id = set.id
        try session.remove(set)
        watch.add(.changeSet(id, SetChange(from: WatchSetValues(), to: WatchSetValues(reps: 3))), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try failure() == WatchCommandError.setMissing.errorDescription)
        watch.add(.finish, workoutID: workout.id)
        service.receive(watch.pending)
        #expect(try failure() == SessionError.nothingLogged.errorDescription)
        #expect(session.active === workout)
    }

    @Test mutating func watchSavesTheWorkout() throws {
        let workout = try startWorkout()
        let sample = UUID()
        watch.add(.recordingStarted, workoutID: workout.id)
        service.receive(watch.pending)
        #expect(workout.healthRecorder == .watch)
        try session.setCompleted(true, firstSet(workout), at: .now.addingTimeInterval(-60))
        watch.add(.finish, workoutID: workout.id)
        watch.add(.recordingSaved(healthKitID: sample), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(session.active == nil)
        #expect(workout.healthKitID == sample)
        #expect(service.log.waiting.isEmpty)
        let ending = try service.currentState().ending(of: workout.id)
        #expect(ending?.result == .finished(at: workout.endedAt!, recorder: .watch, healthKitID: sample))
    }

    @Test mutating func phoneTakesOverASilentWatch() throws {
        let workout = try startWorkout()
        watch.add(.recordingStarted, workoutID: workout.id)
        service.receive(watch.pending)
        try session.setCompleted(true, firstSet(workout))
        try session.finish()
        service.takeOverdueWorkouts()
        #expect(workout.healthRecorder == .watch, "it still waits")
        service.takeOverdueWorkouts(at: .now.addingTimeInterval(HealthHandoff.patience + 1))
        #expect(workout.healthRecorder == .phone)

        // The watch answers after all. It is told the phone's sample counts, so it deletes its own.
        watch.add(.recordingSaved(healthKitID: UUID()), workoutID: workout.id)
        service.receive(watch.pending)
        #expect(workout.healthKitID == nil)
        let result = try service.currentState().ending(of: workout.id)?.result
        #expect(result == .finished(at: workout.endedAt!, recorder: .phone, healthKitID: nil))
    }

    @Test mutating func editsAndDeletesOfWatchWorkoutsGoToTheWatch() throws {
        let workout = try startWorkout()
        let id = workout.id
        watch.add(.recordingStarted, workoutID: id)
        service.receive(watch.pending)
        try session.setCompleted(true, firstSet(workout), at: .now.addingTimeInterval(-60))
        watch.add(.finish, workoutID: id)
        watch.add(.recordingSaved(healthKitID: UUID()), workoutID: id)
        service.receive(watch.pending)

        let end = Date.now.addingTimeInterval(-90)
        try session.edit(workout) { $0.endedAt = end }
        let edit = try #require(try service.currentState().corrections.first)
        #expect(edit.content == .times(start: workout.startedAt, end: end))
        let replacement = UUID()
        watch.add(.sampleCorrected(revision: edit.revision, healthKitID: replacement), workoutID: id)
        service.receive(watch.pending)
        #expect(workout.healthKitID == replacement)
        #expect(try service.currentState().corrections.isEmpty)

        try session.delete(workout)
        #expect(try service.currentState().corrections.map(\.content) == [.deleted])
    }

    @Test func aFailedSaveStillCounts() throws {
        var fails = false
        let session = try WorkoutSessionStore(context: container.mainContext) { context in
            if fails { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
        let service = WatchService(
            session: session, library: try ExerciseLibrary(context: container.mainContext), restTimer: restTimer,
            settings: settings, health: HealthService(session: session, settings: settings), defaults: defaults)
        let workout = try session.start(#require(try container.mainContext.fetch(FetchDescriptor<Routine>()).first))
        let set = try firstSet(workout)
        var watch = WatchOutbox()
        watch.add(
            .completeSet(set.id, SetChange(from: set.watchValues, to: WatchSetValues(weightKilograms: 90, reps: 5)), isCompleted: true),
            workoutID: workout.id)
        fails = true
        service.receive(watch.pending)
        #expect(set.isCompleted)
        #expect(restTimer.isRunning(), "the steps after the save still happen")
        #expect(service.problem is SaveError)
        #expect(service.log.failures.count == 1)
        fails = false
        try session.setCompleted(false, set)
        service.receive(watch.pending)
        #expect(!set.isCompleted, "it is not applied again")
    }

    @Test func discardReachesTheWatch() throws {
        let id = try startWorkout().id
        try session.discard()
        let state = try service.currentState()
        #expect(state.workout == nil)
        #expect(state.ending(of: id)?.result == .discarded)
    }
}
