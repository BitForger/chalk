import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// The plan version 2 of the store shipped with.
private enum ShippedVersion2: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [ChalkSchemaV1.self, ChalkSchemaV2.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: ChalkSchemaV1.self, toVersion: ChalkSchemaV2.self)]
    }
}

@MainActor @Suite struct SchemaV3Tests {
    /// - Parameter versions: the stores written in turn, as installed updates would.
    @Test(arguments: [[1], [2], [1, 2]])
    func olderStoresOpenWithEverythingIntact(versions: [Int]) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "chalk-v3-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Chalk.store")

        var before: ChalkBackup?
        for version in versions {
            let schema = version == 1
                ? Schema(versionedSchema: ChalkSchemaV1.self) : Schema(versionedSchema: ChalkSchemaV2.self)
            let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = version == 1
                ? try ModelContainer(for: schema, configurations: configuration)
                : try ModelContainer(for: schema, migrationPlan: ShippedVersion2.self, configurations: configuration)
            let context = ModelContext(container)
            context.autosaveEnabled = false
            if try context.fetchCount(FetchDescriptor<Workout>()) == 0 { try TestStore.fillVersion1Fields(context) }
            if version == 2 {
                context.insert(TrainingPlan(name: "Kept"))
                context.insert(AvoidedExercise(exerciseID: "Plank"))
                context.insert(SteadinessAnswer(workoutExerciseID: UUID(), isSteady: true))
                try context.save()
            }
            before = try Self.contents(context, version: version)
        }

        let container = try ChalkStore.container(at: url)
        let context = container.mainContext
        let expected = try #require(before)
        #expect(try Self.contents(context, version: versions.last!) == expected)

        context.insert(WorkoutAdjustment(workoutID: UUID(), isLighter: true, minutes: 20))
        context.insert(PlanReview(planID: UUID()))
        try context.save()
        let reopened = ModelContext(try ChalkStore.container(at: url))
        #expect(try reopened.fetch(FetchDescriptor<WorkoutAdjustment>()).map(\.minutes) == [20])
        #expect(try reopened.fetchCount(FetchDescriptor<PlanReview>()) == 1)
    }

    /// Everything a store of that version can hold.
    private static func contents(_ context: ModelContext, version: Int) throws -> ChalkBackup {
        var backup = ChalkBackup(
            createdAt: .distantPast,
            workouts: try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
                .map(ChalkBackup.WorkoutRecord.init),
            routines: try RoutineStore(context: context).all().map(ChalkBackup.RoutineRecord.init),
            customExercises: try context.fetch(FetchDescriptor<CustomExercise>()).map(ChalkBackup.CustomExerciseRecord.init),
            exercisePreferences: try context.fetch(FetchDescriptor<ExercisePreference>(sortBy: [SortDescriptor(\.exerciseID)]))
                .map(ChalkBackup.PreferenceRecord.init))
        if version == 2 {
            backup.plans = try context.fetch(FetchDescriptor<TrainingPlan>()).map(ChalkBackup.PlanRecord.init)
            backup.avoidedExercises = try context.fetch(FetchDescriptor<AvoidedExercise>()).map(ChalkBackup.AvoidedRecord.init)
            backup.steadinessAnswers = try context.fetch(FetchDescriptor<SteadinessAnswer>())
                .map(ChalkBackup.SteadinessRecord.init)
        }
        return backup
    }

    static let version2 = """
    {"avoidedExercises":[{"createdAt":600000000,"exerciseID":"Plank"}],"createdAt":700000000,"customExercises":[],
    "exercisePreferences":[],"format":"dev.bitforger.chalk.backup","plans":[{"createdAt":600000000,
    "id":"00000000-0000-0000-0000-000000000007","name":"Mine","routineIDStrings":[],
    "sharedID":"00000000-0000-0000-0000-000000000007","sortIndex":0}],"routines":[],"steadinessAnswers":[],
    "version":2,"workouts":[]}
    """

    @Test func version2FilesStillOpen() async throws {
        let backup = try ChalkBackup(data: Data(Self.version2.utf8))
        #expect(backup.workoutAdjustments.isEmpty && backup.planReviews.isEmpty)
        let store = try TestStore()
        _ = try await store.transfer.restore(backup, mode: .replace)
        #expect(try await store.transfer.backup().plans == backup.plans)
    }

    @Test func anActiveAdjustmentSurvivesABackupAndCanStillBeUndone() async throws {
        let fixture = try AdjustFixture()
        let workout = try fixture.store.start(fixture.routine())
        let original = Shape(workout)
        try fixture.store.adjust(isLighter: true, minutes: 15)
        let data = try await TransferStore(container: fixture.container).backupData()

        let other = try TestStore()
        _ = try await other.transfer.restore(try ChalkBackup(data: data), mode: .replace)
        let restored = try AdjustFixture(container: other.container)
        try restored.store.adjust(isLighter: false, minutes: nil)
        #expect(Shape(try #require(restored.store.active)) == original)
    }

    @Test func mergeDoesNotBringBackAnUndoneAdjustment() async throws {
        let store = try TestStore()
        let fixture = try AdjustFixture(container: store.container)
        _ = try fixture.store.start(fixture.routine())
        try fixture.store.adjust(isLighter: true, minutes: nil)
        let plan = try #require(try fixture.plans.all().first)
        try fixture.plans.markReviewed(plan, at: Date(timeIntervalSinceReferenceDate: 10))
        let backup = try await store.transfer.backup()
        try fixture.store.adjust(isLighter: false, minutes: nil)
        try fixture.plans.markReviewed(plan, at: Date(timeIntervalSinceReferenceDate: 20))
        _ = try await store.transfer.restore(backup, mode: .merge)
        let now = try await store.transfer.backup()
        #expect(now.workoutAdjustments.isEmpty)
        #expect(now.planReviews.map(\.reviewedAt) == [Date(timeIntervalSinceReferenceDate: 20)])

        // Into a store without the workout, it comes along.
        let empty = try TestStore()
        _ = try await empty.transfer.restore(backup, mode: .merge)
        #expect(try await empty.transfer.backup().workoutAdjustments == backup.workoutAdjustments)
    }

    @Test func aReplaceRemovesBothAndTheyAloneAreWorthACopy() async throws {
        let store = try TestStore()
        let context = ModelContext(store.container)
        context.insert(PlanReview(planID: UUID()))
        try context.save()
        let other = try TestStore()
        try other.addWorkout("Theirs")
        #expect(try await store.transfer.restore(try await other.transfer.backup(), mode: .replace).savedSafetyCopy)
        #expect(try store.count(PlanReview.self) == 0 && store.count(WorkoutAdjustment.self) == 0)
    }
}
