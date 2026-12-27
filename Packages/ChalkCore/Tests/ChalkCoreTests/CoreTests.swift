import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@Suite struct CatalogTests {
    let catalog = ExerciseCatalog.bundled

    @Test func loadsEveryExerciseWithUniqueIDs() {
        #expect(catalog.exercises.count == 980)
        #expect(Set(catalog.exercises.map(\.id)).count == 980)
        #expect(catalog.exercises.allSatisfy { !$0.primaryMuscles.isEmpty })
    }

    @Test(arguments: [
        ("Barbell_Squat", TrackingStyle.weightAndReps), ("Pullups", .bodyweightReps),
        ("Plank", .duration), ("Running_Treadmill", .distanceAndDuration),
    ])
    func picksTrackingStyle(id: String, expected: TrackingStyle) throws {
        #expect(try #require(catalog[id]).tracking == expected)
    }

    @Test func alternateNamesAreFilledInAndDiffer() {
        let named = catalog.exercises.filter { !$0.alternateNames.isEmpty }
        #expect(!named.isEmpty)
        for exercise in named {
            let names = exercise.allNames.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            #expect(!names.contains(""), "\(exercise.id)")
            #expect(Set(names).count == names.count, "\(exercise.id)")
        }
    }
}

@Suite struct UnitTests {
    @Test(arguments: [45.0, 135, 137.5, 225, 2.5])
    func poundsSurviveStorage(pounds: Double) {
        let unit = WeightUnit.pounds
        #expect(abs(unit.value(fromKilograms: unit.kilograms(from: pounds)) - pounds) < 1e-9)
    }

    @Test func oneRepMax() {
        #expect(OneRepMax.estimate(weightKilograms: 100, reps: 1) == 100)
        #expect(OneRepMax.estimate(weightKilograms: 90, reps: 10) == 120)
        #expect(OneRepMax.estimate(weightKilograms: 90, reps: 13) == nil)
        #expect(OneRepMax.estimate(weightKilograms: 0, reps: 5) == nil)
    }
}

@MainActor
private final class Recorder: WorkoutObserver {
    var events: [String] = []
    func workoutDidStart(_ workout: Workout) { events.append("start") }
    func workoutDidChange(_ workout: Workout) { events.append("change") }
    func workoutDidFinish(_ workout: Workout) { events.append("finish") }
    func workoutDidDiscard(id: UUID) { events.append("discard") }
    func finishedWorkoutDidChange(_ workout: Workout) { events.append("edit") }
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) { events.append("delete") }
}

@MainActor @Suite struct SessionTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!
    let bench = ExerciseCatalog.bundled["Barbell_Bench_Press_-_Medium_Grip"]!

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }

    @Test func onlyOneWorkoutCanBeActive() throws {
        let first = try store.startEmpty()
        #expect(throws: SessionError.alreadyActive) { try store.startEmpty() }
        #expect(throws: SessionError.alreadyActive) { try store.startRepeat(of: first) }
        #expect(try count(Workout.self) == 1)
    }

    @Test func everyChangeIsSavedAtOnce() throws {
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        try store.edit(workout) { _ in exercise.orderedSets[0].weightKilograms = 100 }
        let saved = try ModelContext(container).fetch(FetchDescriptor<WorkoutSet>())
        #expect(saved.map(\.weightKilograms) == [100])
    }

    @Test func newSetCopiesTheLastOneUnfinished() throws {
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        let first = exercise.orderedSets[0]
        try store.edit(workout) { _ in first.weightKilograms = 80; first.reps = 5 }
        try store.setCompleted(true, first)
        let second = try store.addSet(to: exercise)
        #expect(second.weightKilograms == 80)
        #expect(second.reps == 5)
        #expect(!second.isCompleted)
        #expect(exercise.orderedSets.map(\.sortIndex) == [0, 1])
    }

    @Test func finishingRemovesUnfinishedSetsAndEmptyExercises() throws {
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        try store.addExercise(bench, to: workout)
        #expect(throws: SessionError.nothingLogged) { try store.finish() }
        try store.setCompleted(true, exercise.orderedSets[0])
        try store.addSet(to: exercise)
        try store.finish()
        #expect(store.active == nil)
        #expect(workout.orderedExercises.map(\.exerciseID) == [squat.id])
        #expect(try count(WorkoutSet.self) == 1)
        #expect(try count(WorkoutExercise.self) == 1)
    }

    @Test func discardDeletesEverything() throws {
        let workout = try store.startEmpty()
        try store.addExercise(squat, to: workout)
        try store.discard()
        #expect(store.active == nil)
        #expect(try count(Workout.self) == 0)
        #expect(try count(WorkoutSet.self) == 0)
    }

    @Test func movingAndRemovingKeepsOrderContiguous() throws {
        let workout = try store.startEmpty()
        for exercise in [squat, bench, ExerciseCatalog.bundled["Pullups"]!] {
            try store.addExercise(exercise, to: workout)
        }
        let ids = workout.orderedExercises.map(\.id)
        try store.reorderExercises(in: workout, to: [ids[1], ids[2], ids[0]])
        #expect(workout.orderedExercises.map(\.exerciseID) == [bench.id, "Pullups", squat.id])
        try store.reorderExercises(in: workout, to: ids)
        #expect(workout.orderedExercises.map(\.exerciseID) == [squat.id, bench.id, "Pullups"])
        // Exercises left out of the order keep theirs and come first.
        try store.reorderExercises(in: workout, to: [ids[2], ids[0]])
        #expect(workout.orderedExercises.map(\.id) == [ids[1], ids[2], ids[0]])
        try store.reorderExercises(in: workout, to: ids)
        try store.remove(workout.orderedExercises[1])
        #expect(workout.orderedExercises.map(\.sortIndex) == [0, 1])
    }

    @Test func activeWorkoutSurvivesRelaunch() throws {
        let workout = try store.startEmpty(title: "Legs")
        let relaunched = try WorkoutSessionStore(context: ModelContext(container))
        #expect(relaunched.active?.id == workout.id)
    }

    @Test func routineAndRepeatCopyTargets() throws {
        try SampleData.fill(container.mainContext)
        let routine = try #require(try container.mainContext.fetch(FetchDescriptor<Routine>()).first { $0.name == "Workout A" })
        let workout = try store.start(routine)
        #expect(workout.routineID == routine.id)
        #expect(workout.orderedExercises.count == 3)
        #expect(workout.orderedExercises[0].orderedSets.allSatisfy { $0.targetRepsLower == 5 && !$0.isCompleted })
        try store.discard()
        let last = try #require(try WorkoutHistory(context: container.mainContext).finished(limit: 1).first)
        let again = try store.startRepeat(of: last)
        #expect(again.completedSets.isEmpty)
        #expect(again.orderedExercises.map(\.exerciseID) == last.orderedExercises.map(\.exerciseID))
    }

    @Test func observersHearEachEvent() throws {
        let recorder = Recorder()
        store.add(observer: recorder)
        let workout = try store.startEmpty()
        let exercise = try store.addExercise(squat, to: workout)
        try store.setCompleted(true, exercise.orderedSets[0])
        try store.finish()
        try store.edit(workout) { $0.title = "Legs" }
        try store.delete(workout)
        #expect(recorder.events == ["start", "change", "change", "finish", "edit", "delete"])
    }
}

@MainActor @Suite struct LibraryAndHistoryTests {
    let container: ModelContainer
    let library: ExerciseLibrary

    init() throws {
        container = try ChalkStore.inMemory()
        library = try ExerciseLibrary(context: container.mainContext)
    }

    @Test func searchMatchesWordsInAnyOrder() {
        #expect(library.search("press bench").contains { $0.id == "Barbell_Bench_Press_-_Medium_Grip" })
        #expect(library.search("squat", muscle: .biceps).isEmpty)
    }

    @Test func searchFindsAlternateNamesWithoutMixingNames() {
        #expect(library.search("curl nordic").contains { $0.id == "Floor_Glute-Ham_Raise" })
        #expect(!library.search("nordic raise").contains { $0.id == "Floor_Glute-Ham_Raise" })
    }

    @Test func hiddenExercisesLeaveSearchButStayResolvable() throws {
        try library.setHidden(true, for: "Barbell_Squat")
        #expect(!library.search("barbell squat").contains { $0.id == "Barbell_Squat" })
        #expect(library.definition(for: "Barbell_Squat") != nil)
    }

    @Test func customExerciseLifecycle() throws {
        let draft = ExerciseDefinition(id: "", name: " Sled Push ", primaryMuscles: [.quadriceps], isCustom: true)
        var saved = try library.saveCustom(draft)
        #expect(saved.name == "Sled Push")
        #expect(saved.id.hasPrefix("custom."))
        saved.name = "Heavy Sled Push"
        #expect(try library.saveCustom(saved).id == saved.id)
        #expect(library.all.count == 981)
        try library.deleteCustom(saved.id)
        #expect(library.definition(for: saved.id) == nil)
    }

    @Test func previousSetsAndRecordsIgnoreWarmUps() throws {
        try SampleData.fill(container.mainContext)
        let history = WorkoutHistory(context: container.mainContext)
        #expect(try history.finished().count == 40)
        #expect(try history.previousSets(for: "Barbell_Squat").count == 4)
        let records = try history.records(for: "Barbell_Squat")
        #expect(records[.heaviestWeight] == 130)
        #expect(records[.mostReps] == 5)
        let better = WorkoutSet(weightKilograms: 140, reps: 1, completedAt: .now)
        #expect(records.broken(by: better) == [.heaviestWeight])
        #expect(ExerciseRecords().broken(by: better).isEmpty)
    }

    @Test func settingsPersist() throws {
        let defaults = try #require(UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        #expect(settings.startsRestAutomatically)
        settings.weightUnit = .pounds
        settings.pinnedExerciseIDs = ["Pullups"]
        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.weightUnit == .pounds)
        #expect(reloaded.pinnedExerciseIDs == ["Pullups"])
    }
}
