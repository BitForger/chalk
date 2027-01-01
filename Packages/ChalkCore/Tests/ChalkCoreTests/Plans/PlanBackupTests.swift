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
        #expect(backup.plans.isEmpty && backup.avoidedExercises.isEmpty && backup.steadinessAnswers.isEmpty)
        for mode in [RestoreMode.merge, .replace] {
            _ = try await store.transfer.restore(backup, mode: mode)
            let now = try await store.transfer.backup()
            #expect(now.version == ChalkBackup.currentVersion)
            #expect(now.workouts == backup.workouts)
            #expect(now.routines == backup.routines)
            #expect(now.customExercises == backup.customExercises)
            #expect(now.exercisePreferences == backup.exercisePreferences)
        }
    }

    @Test func mergeAddsOnlyMissingPlansAvoidedAndAnswers() async throws {
        try store.fillEveryField()
        let backup = try await store.transfer.backup()
        let context = ModelContext(store.container)
        let plan = try #require(try PlanStore(context: context).all().last)
        context.delete(plan)
        let kept = try #require(try PlanStore(context: context).all().first)
        kept.name = "Edited"
        try context.fetch(FetchDescriptor<AvoidedExercise>(predicate: #Predicate { $0.exerciseID == "Plank" }))
            .forEach(context.delete)
        let answers = try context.fetch(FetchDescriptor<SteadinessAnswer>(sortBy: [SortDescriptor(\.answeredAt)]))
        answers[0].isSteady.toggle()
        context.delete(answers[1])
        try context.save()

        _ = try await store.transfer.restore(backup, mode: .merge)
        let now = try await store.transfer.backup()
        #expect(Set(now.plans.map(\.id)) == Set(backup.plans.map(\.id)))
        #expect(now.plans.first { $0.id == kept.id }?.name == "Edited")
        #expect(now.avoidedExercises == backup.avoidedExercises)
        #expect(now.steadinessAnswers.count == 2)
        #expect(now.steadinessAnswers.first?.isSteady == !backup.steadinessAnswers[0].isSteady)
    }

    @Test func replaceSwapsTheNewModelsToo() async throws {
        let context = ModelContext(store.container)
        context.insert(TrainingPlan(name: "Mine"))
        context.insert(AvoidedExercise(exerciseID: "Mine"))
        context.insert(SteadinessAnswer(workoutExerciseID: UUID(), isSteady: true))
        try context.save()
        let other = try TestStore()
        try other.addWorkout("Theirs")
        let result = try await store.transfer.restore(try await other.transfer.backup(), mode: .replace)
        // Plans and answers alone are enough to be worth a safety copy.
        #expect(result.savedSafetyCopy)
        #expect(try store.count(TrainingPlan.self) == 0)
        #expect(try store.count(AvoidedExercise.self) == 0)
        #expect(try store.count(SteadinessAnswer.self) == 0)
        let copy = try #require(try store.safetyCopies.all().first)
        #expect(try ChalkBackup(data: Data(contentsOf: copy.url)).plans.map(\.name) == ["Mine"])
    }

    @Test func repeatedNewItemsAreRepaired() throws {
        var backup = try ChalkBackup(data: Data(Self.version1.utf8))
        #expect(!backup.isEmpty)
        let id = UUID()
        backup.avoidedExercises = [.init(exerciseID: "a", createdAt: .now), .init(exerciseID: "a", createdAt: .now)]
        backup.steadinessAnswers = [
            .init(workoutExerciseID: id, isSteady: false, answeredAt: .distantPast),
            .init(workoutExerciseID: id, isSteady: true, answeredAt: .now),
        ]
        let plan = ChalkBackup.PlanRecord(
            id: id, name: "P", sortIndex: 0, createdAt: .now, routineIDStrings: [], sharedID: id)
        backup.plans = [plan, plan]
        let repaired = backup.repaired()
        #expect(repaired.plans.count == 1)
        #expect(repaired.avoidedExercises.count == 1)
        #expect(repaired.steadinessAnswers.map(\.isSteady) == [true])

        let only = ChalkBackup(
            createdAt: .now, workouts: [], routines: [], customExercises: [], exercisePreferences: [], plans: [plan])
        #expect(!only.isEmpty)
    }
}
