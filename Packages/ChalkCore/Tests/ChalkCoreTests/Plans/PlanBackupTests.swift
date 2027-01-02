import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct PlanBackupTests {
    let store: TestStore

    init() throws { store = try TestStore() }

    /// Written the way Chalk wrote version 1, with none of the arrays added later.
    static let version1 = """
    {"createdAt":700000000,"customExercises":[{"createdAt":600000000,"equipmentRaw":"machine",
    "exerciseID":"custom.1","instructions":"","name":"Sled","primaryMusclesRaw":["quadriceps"],
    "secondaryMusclesRaw":[],"trackingRaw":"duration"}],"exercisePreferences":[{"exerciseID":"Plank",
    "isFavorite":true,"isHidden":false,"note":"Elbows","updatedAt":600000000}],
    "format":"dev.bitforger.chalk.backup","routines":[{"createdAt":600000000,"exercises":[{
    "exerciseID":"Plank","exerciseName":"Plank","id":"00000000-0000-0000-0000-000000000002","notes":"",
    "sets":[{"durationSeconds":60,"id":"00000000-0000-0000-0000-000000000003","kindRaw":"working",
    "sortIndex":0}],"sortIndex":0}],"id":"00000000-0000-0000-0000-000000000001","name":"Core",
    "notes":"","sortIndex":0}],"version":1,"workouts":[{"endedAt":600000100,"exercises":[{
    "exerciseID":"Barbell_Squat","exerciseName":"Barbell Squat","id":"00000000-0000-0000-0000-000000000005",
    "notes":"","sets":[{"completedAt":600000050,"id":"00000000-0000-0000-0000-000000000006",
    "kindRaw":"working","reps":5,"sortIndex":0,"weightKilograms":100}],"sortIndex":0}],
    "healthRecorderRaw":"phone","id":"00000000-0000-0000-0000-000000000004","notes":"",
    "routineID":"00000000-0000-0000-0000-000000000001","startedAt":600000000,"title":"Old"}]}
    """

    @Test func version1FilesStillOpenAndRestore() async throws {
        let backup = try ChalkBackup(data: Data(Self.version1.utf8))
        #expect(backup.version == 1)
        #expect(backup.plans.isEmpty)
        for mode in [RestoreMode.merge, .replace] {
            _ = try await store.transfer.restore(backup, mode: mode)
            let now = try await store.transfer.backup()
            #expect(now.version == ChalkBackup.currentVersion)
            // Missing in the file is the same as no.
            var expected = backup
            (expected.workouts[0].isLighter, expected.workouts[0].wasShortened) = (false, false)
            expected.exercisePreferences[0].isAvoided = false
            #expect(now.workouts == expected.workouts)
            #expect(now.routines == expected.routines)
            #expect(now.customExercises == expected.customExercises)
            #expect(now.exercisePreferences == expected.exercisePreferences)
        }
    }

    @Test func mergeAddsMissingPlansAndLeavesTheOthers() async throws {
        try store.fillEveryField()
        let backup = try await store.transfer.backup()
        let context = ModelContext(store.container)
        context.delete(try #require(try PlanStore(context: context).all().last))
        let kept = try #require(try PlanStore(context: context).all().first)
        kept.name = "Edited"
        try context.save()

        _ = try await store.transfer.restore(backup, mode: .merge)
        let now = try await store.transfer.backup()
        #expect(Set(now.plans.map(\.id)) == Set(backup.plans.map(\.id)))
        #expect(now.plans.first { $0.id == kept.id }?.name == "Edited")
    }

    @Test func replaceSwapsPlansToo() async throws {
        let context = ModelContext(store.container)
        context.insert(TrainingPlan(name: "Mine"))
        try context.save()
        let other = try TestStore()
        try other.addWorkout("Theirs")
        let result = try await store.transfer.restore(try await other.transfer.backup(), mode: .replace)
        // A plan alone is enough to be worth a safety copy.
        #expect(result.savedSafetyCopy)
        #expect(try store.count(TrainingPlan.self) == 0)
        let copy = try #require(try store.safetyCopies.all().first)
        #expect(try ChalkBackup(data: Data(contentsOf: copy.url)).plans.map(\.name) == ["Mine"])
    }

    /// Version 4 and earlier kept these apart from the items they belong to.
    @Test func whatEarlierFilesKeptApartGoesOnTheItems() async throws {
        let text = String(Self.version1.dropLast()) + """
        ,"avoidedExercises":[{"createdAt":5,"exerciseID":"Plank"},{"createdAt":6,"exerciseID":"Pullups"}],
        "plans":[{"createdAt":600000000,"id":"00000000-0000-0000-0000-000000000007","name":"Mine",
        "routineIDStrings":[],"sharedID":"00000000-0000-0000-0000-000000000007","sortIndex":0}],
        "steadinessAnswers":[
        {"answeredAt":9,"isSteady":false,"workoutExerciseID":"00000000-0000-0000-0000-000000000005"},
        {"answeredAt":8,"isSteady":true,"workoutExerciseID":"00000000-0000-0000-0000-000000000005"},
        {"answeredAt":8,"isSteady":true,"workoutExerciseID":"00000000-0000-0000-0000-000000000099"}],
        "workoutAdjustments":[{"createdAt":9,"isLighter":true,"minutes":30,"wasShortened":true,
        "workoutID":"00000000-0000-0000-0000-000000000004"}],
        "planReviews":[{"planChangedAt":3,"planID":"00000000-0000-0000-0000-000000000007","reviewedAt":4}],
        "routineGoals":[{"chosenAt":5,"goalRaw":"getStronger","routineID":"00000000-0000-0000-0000-000000000001"}],
        "routineSetStarts":[{"chosenAt":7,"reps":8,"setID":"00000000-0000-0000-0000-000000000003",
        "weightKilograms":80}]}
        """
        let backup = try ChalkBackup(data: Data(text.utf8))
        _ = try await store.transfer.restore(backup, mode: .replace)
        let context = ModelContext(store.container)
        let workout = try #require(try store.workouts().first)
        #expect(workout.adjustment == SessionAdjustment(isLighter: true, minutes: 30, wasShortened: true))
        #expect(workout.orderedExercises.map(\.isSteady) == [false])
        let plan = try #require(try PlanStore(context: context).all().first)
        #expect(plan.reviewedAt == Date(timeIntervalSinceReferenceDate: 4))
        #expect(plan.rewrittenAt == Date(timeIntervalSinceReferenceDate: 3))
        let routine = try #require(try RoutineStore(context: context).all().first)
        #expect(routine.goal == .getStronger)
        #expect(routine.orderedExercises[0].orderedSets[0].start
            == SetStart(reps: 8, weightKilograms: 80, chosenAt: Date(timeIntervalSinceReferenceDate: 7)))
        let library = try ExerciseLibrary(context: context)
        #expect(library.avoidedIDs == ["Plank", "Pullups"])
        #expect(library.isFavorite("Plank") && library.note(for: "Plank") == "Elbows")
    }

    @Test func repeatedNewItemsAreRepaired() throws {
        var backup = try ChalkBackup(data: Data(Self.version1.utf8))
        #expect(!backup.isEmpty)
        let id = UUID()
        let plan = ChalkBackup.PlanRecord(
            id: id, name: "P", sortIndex: 0, createdAt: .now, routineIDStrings: [], sharedID: id)
        backup.plans = [plan, plan]
        let repaired = backup.repaired()
        #expect(repaired.plans.count == 1)

        let only = ChalkBackup(
            createdAt: .now, workouts: [], routines: [], customExercises: [], exercisePreferences: [], plans: [plan])
        #expect(!only.isEmpty)
    }
}
