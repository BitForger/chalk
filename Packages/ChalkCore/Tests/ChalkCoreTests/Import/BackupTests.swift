import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@Suite struct BackupTests {
    let store: TestStore

    init() throws { store = try TestStore() }

    /// Fails when a stored field is added without also adding it to the backup.
    @Test func backupHoldsEveryStoredField() async throws {
        try store.fillEveryField()
        let data = try await store.transfer.backupData()
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        func objects(_ value: Any?) -> [[String: Any]] { value as? [[String: Any]] ?? [] }
        func fields(_ objects: [[String: Any]]) -> Set<String> { Set(objects.flatMap(\.keys)) }
        let workouts = objects(root["workouts"])
        let exercises = workouts.flatMap { objects($0["exercises"]) }
        let routines = objects(root["routines"])
        let planned = routines.flatMap { objects($0["exercises"]) }
        let written: [String: Set<String>] = [
            "Workout": fields(workouts), "WorkoutExercise": fields(exercises),
            "WorkoutSet": fields(exercises.flatMap { objects($0["sets"]) }),
            "Routine": fields(routines), "RoutineExercise": fields(planned),
            "RoutineSet": fields(planned.flatMap { objects($0["sets"]) }),
            "CustomExercise": fields(objects(root["customExercises"])),
            "ExercisePreference": fields(objects(root["exercisePreferences"])),
            "TrainingPlan": fields(objects(root["plans"])),
            "AvoidedExercise": fields(objects(root["avoidedExercises"])),
            "SteadinessAnswer": fields(objects(root["steadinessAnswers"])),
            "WorkoutAdjustment": fields(objects(root["workoutAdjustments"])),
            "PlanReview": fields(objects(root["planReviews"])),
            "RoutineGoal": fields(objects(root["routineGoals"])),
            "RoutineSetStart": fields(objects(root["routineSetStarts"])),
        ]
        let entities = Schema(versionedSchema: ChalkSchemaV4.self).entities
        #expect(Set(entities.map(\.name)) == Set(written.keys))
        for entity in entities {
            let stored = Set(entity.attributes.map(\.name)) .union(entity.relationships.map(\.name).filter { ["exercises", "sets"].contains($0) })
            #expect(written[entity.name] == stored, "\(entity.name)")
        }
    }

    @Test func everyFieldSurvivesARoundTrip() async throws {
        try store.fillEveryField()
        let original = try await store.transfer.backup()
        let decoded = try ChalkBackup(data: original.encoded())
        #expect(decoded == original)

        let other = try TestStore()
        _ = try await other.transfer.restore(decoded, mode: .replace)
        #expect(try await other.transfer.backup(at: original.createdAt) == original)

        // Check a few values against the models themselves, not only against another backup.
        let workout = try #require(try other.workouts().last)
        #expect(workout.startedAt == Date(timeIntervalSinceReferenceDate: 700_000_000.123456))
        #expect(workout.healthRecorder == .watch)
        #expect(workout.healthKitID != nil)
        let set = try #require(workout.completedSets.first)
        #expect((set.weightKilograms, set.reps, set.rpe) == (102.05828325, 5, 8.5))
        #expect((set.targetRepsLower, set.targetRepsUpper, set.distanceMeters) == (4, 6, 1609.344))
        let empty = try #require(workout.orderedExercises.last?.orderedSets.first)
        #expect(empty.weightKilograms == nil && empty.reps == nil && empty.rpe == nil && empty.completedAt == nil)
    }

    /// They are not in the store, so nothing else would notice if they were left out.
    @Test func plateSettingsAreInBackupsAndSafetyCopies() async throws {
        var plates = ChalkBackup.PlateRecord()
        plates.usualBars = ["pounds": 35]
        plates.bars = ["pounds": ["Barbell_Curl": 0], "kilograms": ["Barbell_Squat": 15]]
        plates.startWeights = ["kilograms": ["Leg_Press": 50]]
        plates.missingPlates = ["kilograms": [1.25, 25]]
        let copies = store.safetyCopies
        let transfer = TransferStore(container: store.container, safetyCopies: copies, plateSettings: plates)
        #expect(try ChalkBackup(data: try await transfer.backupData()).plateSettings == plates)

        // Kept even when there is nothing else to keep.
        let result = try await transfer.restore(try await TestStore().transfer.backup(), mode: .replace)
        #expect(result.savedSafetyCopy)
        let copy = try #require(try copies.all().first)
        #expect(try ChalkBackup(data: Data(contentsOf: copy.url)).plateSettings == plates)
    }

    @Test func aBackupFromBeforePlateSettingsStillOpens() async throws {
        try store.addWorkout("Old")
        let text = String(decoding: try await store.transfer.backupData(), as: UTF8.self)
        #expect(!text.contains("plateSettings"))
        let older = text.replacingOccurrences(of: "\"version\":4", with: "\"version\":3")
        let backup = try ChalkBackup(data: Data(older.utf8))
        #expect(backup.plateSettings == nil)
        #expect(backup.workouts.count == 1)
    }

    @Test func numbersJSONCannotHoldSurvive() async throws {
        let context = ModelContext(store.container)
        let workout = Workout(endedAt: .now)
        context.insert(workout)
        let exercise = WorkoutExercise(exerciseID: "a", exerciseName: "a")
        exercise.workout = workout
        WorkoutSet(weightKilograms: .infinity).exercise = exercise
        try context.save()
        let backup = try ChalkBackup(data: try await store.transfer.backupData())
        #expect(backup.workouts[0].exercises[0].sets[0].weightKilograms == .infinity)
    }

    @Test func refusesNewerAndDamagedFiles() async throws {
        try store.fillEveryField()
        let text = String(decoding: try await store.transfer.backupData(), as: UTF8.self)
        let newer = text.replacingOccurrences(of: "\"version\":\(ChalkBackup.currentVersion)", with: "\"version\":\(ChalkBackup.currentVersion + 1)")
        #expect(throws: TransferError.newerVersion(app: "Chalk")) { try TransferFile.read(Data(newer.utf8)) }
        // A newer layout may differ completely. The version must still be noticed.
        let unknown = #"{"format":"dev.bitforger.chalk.backup","version":9,"history":{}}"#
        #expect(throws: TransferError.newerVersion(app: "Chalk")) { try TransferFile.read(Data(unknown.utf8)) }
        #expect(throws: TransferError.damaged) { try TransferFile.read(Data(text.utf8.dropLast(40))) }
        let missing = text.replacingOccurrences(of: "\"startedAt\"", with: "\"began\"")
        #expect(throws: TransferError.damaged) { try TransferFile.read(Data(missing.utf8)) }
        #expect(throws: TransferError.empty) { try TransferFile.read(Data()) }
        #expect(throws: TransferError.unknownFile) { try TransferFile.read(Data(#"{"a":1}"#.utf8)) }
    }

    @Test func mergeAddsOnlyWhatIsMissing() async throws {
        try store.fillEveryField()
        let backup = try await store.transfer.backup()
        let again = try await store.transfer.restore(backup, mode: .merge)
        #expect(again == RestoreResult(knownWorkouts: 2))
        #expect(try await store.transfer.backup(at: backup.createdAt) == backup)

        // Change one workout, delete another and add a third. Merging brings back only the deleted one.
        let context = ModelContext(store.container)
        let workouts = try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
        workouts[0].title = "Edited"
        context.delete(workouts[1])
        try context.save()
        try store.addWorkout("New")
        let result = try await store.transfer.restore(backup, mode: .merge)
        #expect(result.addedWorkouts == 1)
        #expect(Set(try store.workouts().map(\.title)) == ["Edited", "New", "Push “A”, heavy"])
        #expect(try store.count(Routine.self) == 2)
        #expect(try store.count(CustomExercise.self) == 1)
        #expect(try store.count(ExercisePreference.self) == 2)
    }

    @Test func mergeRecognizesTheSameImportFromAnotherDevice() async throws {
        let file = try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps\n2024-01-01 10:00:00,A,Squat (Barbell),1,100,5", weight: .kilograms)
        _ = try await store.transfer.add(file)
        let other = try TestStore()
        _ = try await other.transfer.add(file)
        let result = try await store.transfer.restore(try await other.transfer.backup(), mode: .merge)
        #expect(result == RestoreResult(knownWorkouts: 1))
        #expect(try store.count(Workout.self) == 1)
    }

    @Test func replaceKeepsASafetyCopyThatCanBeRestored() async throws {
        try store.addWorkout("Old")
        let before = try await store.transfer.backup()
        let other = try TestStore()
        try other.addWorkout("From backup")
        _ = try await store.transfer.restore(try await other.transfer.backup(), mode: .replace)
        #expect(try store.workouts().map(\.title) == ["From backup"])
        #expect(try store.count(WorkoutSet.self) == 1)

        let copy = try #require(try store.safetyCopies.all().first)
        let saved = try ChalkBackup(data: Data(contentsOf: copy.url))
        _ = try await store.transfer.restore(saved, mode: .replace)
        #expect(try await store.transfer.backup(at: before.createdAt) == before)
        #expect(try store.safetyCopies.all().count == 2)
        try store.safetyCopies.delete(copy)
        #expect(try store.safetyCopies.all().count == 1)
    }

    @Test func aSafetyCopyCanBeKeptAtAnyTime() async throws {
        #expect(try await !store.transfer.saveSafetyCopy())
        #expect(try store.safetyCopies.all().isEmpty)

        try store.addWorkout("Old")
        let before = try await store.transfer.backup()
        #expect(try await store.transfer.saveSafetyCopy(at: before.createdAt))
        let copy = try #require(try store.safetyCopies.all().first)
        #expect(try ChalkBackup(data: Data(contentsOf: copy.url)) == before)
    }

    @Test func aFailureLeavesEverythingAsItWas() async throws {
        struct Failure: Error {}
        try store.fillEveryField()
        // Replacing is refused while a workout is in progress, so end it first.
        let context = ModelContext(store.container)
        for workout in try context.fetch(FetchDescriptor<Workout>()) where workout.isActive { workout.endedAt = .now }
        try context.save()
        let before = try await store.transfer.backup()
        let other = try TestStore()
        try other.addWorkout("Other")
        let backup = try await other.transfer.backup()
        let file = try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps\n2024-01-01 10:00:00,A,B,1,1,1")
        await store.transfer.setBeforeSave { throw Failure() }
        await #expect(throws: Failure.self) { try await store.transfer.restore(backup, mode: .replace) }
        await #expect(throws: Failure.self) { try await store.transfer.restore(backup, mode: .merge) }
        await #expect(throws: Failure.self) { try await store.transfer.add(file) }
        #expect(try await store.transfer.backup(at: before.createdAt) == before)
    }

    @Test func nothingIsReplacedWithoutASafetyCopy() async throws {
        try store.addWorkout("Old")
        // A file where the folder should be makes writing impossible.
        try Data().write(to: store.folder)
        let empty = ChalkBackup(createdAt: .now, workouts: [], routines: [], customExercises: [], exercisePreferences: [])
        await #expect(throws: TransferError.safetyCopyFailed) { try await store.transfer.restore(empty, mode: .replace) }
        #expect(try store.count(Workout.self) == 1)
    }

    @Test func atMostOneWorkoutIsActiveAfterRestoring() async throws {
        let other = try TestStore()
        let day = Date(timeIntervalSinceReferenceDate: 500_000_000)
        try other.addWorkout("Older", start: day, finished: false)
        try other.addWorkout("Newer", start: day + 86_400, finished: false)
        let backup = try await other.transfer.backup()

        _ = try await store.transfer.restore(backup, mode: .replace)
        #expect(try store.workouts().filter(\.isActive).map(\.title) == ["Newer"])
        #expect(try store.workouts().first?.endedAt == day + 30)
        let mine = try store.workouts().first { $0.isActive }?.id
        await #expect(throws: TransferError.workoutInProgress) {
            try await store.transfer.restore(backup, mode: .replace, ownWorkoutID: mine)
        }

        let busy = try TestStore()
        try busy.addWorkout("Mine", start: day - 86_400, finished: false)
        _ = try await busy.transfer.restore(backup, mode: .merge)
        #expect(try busy.workouts().filter(\.isActive).map(\.title) == ["Mine"])
        #expect(try busy.workouts().count == 3)
    }

    @Test func repeatedIDsAreRepaired() async throws {
        try store.addWorkout("One")
        var backup = try await store.transfer.backup()
        var different = backup.workouts[0]
        different.title = "Different"
        backup.workouts += [backup.workouts[0], different]
        let other = try TestStore()
        _ = try await other.transfer.restore(backup, mode: .replace)
        let workouts = try other.workouts()
        #expect(Set(workouts.map(\.title)) == ["One", "Different"])
        #expect(Set(workouts.map(\.id)).count == 2)
    }

    @MainActor
    @Test func storesSeeTheResultAfterReloading() async throws {
        let session = try WorkoutSessionStore(context: store.container.mainContext)
        let library = try ExerciseLibrary(context: store.container.mainContext)
        try store.addWorkout("Old")
        #expect(try WorkoutHistory(context: session.context).finished().map(\.title) == ["Old"])
        let other = try TestStore()
        try other.fillEveryField()
        _ = try await store.transfer.restore(try await other.transfer.backup(), mode: .replace)
        try session.reload()
        try library.reload()
        #expect(session.active != nil)
        #expect(try WorkoutHistory(context: session.context).finished().map(\.title) == ["Push “A”, heavy"])
        #expect(library.isFavorite("Plank"))
        #expect(library.search("sled push").contains { $0.isCustom })
        try session.finishOrDiscard()
        #expect(try store.count(Workout.self) == 1)
    }
}

extension WorkoutSessionStore {
    fileprivate func finishOrDiscard() throws {
        do { try finish() } catch SessionError.nothingLogged { try discard() }
    }
}
