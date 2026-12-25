import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// A store written by the version that shipped must open unchanged.
@MainActor @Suite struct PlanMigrationTests {
    @Test func aVersion1StoreOpensWithEverythingIntact() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "chalk-migration-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Chalk.store")
        let old = try writeVersion1(at: url)

        let container = try ChalkStore.container(at: url)
        let context = container.mainContext
        #expect(try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
            .map(ChalkBackup.WorkoutRecord.init) == old.workouts)
        #expect(try RoutineStore(context: context).all().map(ChalkBackup.RoutineRecord.init) == old.routines)
        #expect(try context.fetch(FetchDescriptor<CustomExercise>())
            .map(ChalkBackup.CustomExerciseRecord.init) == old.custom)
        #expect(try context.fetch(FetchDescriptor<ExercisePreference>(sortBy: [SortDescriptor(\.exerciseID)]))
            .map(ChalkBackup.PreferenceRecord.init) == old.preferences)

        // The new models can be written and read, next to the old ones.
        let routine = try #require(try RoutineStore(context: context).all().last)
        let plans = PlanStore(context: context)
        let plan = try plans.create(name: "New", request: PlanRequest(), days: [RoutineDraft(routine)])
        try ExerciseLibrary(context: context).setAvoided(true, for: "Plank")
        let exercise = try #require(try context.fetch(FetchDescriptor<WorkoutExercise>()).first)
        try WorkoutSessionStore(context: context).setSteady(true, for: exercise)

        let reopened = ModelContext(try ChalkStore.container(at: url))
        #expect(try PlanStore(context: reopened).all().map(\.id) == [plan.id])
        #expect(try PlanStore(context: reopened).all().first?.request == PlanRequest())
        #expect(try reopened.fetch(FetchDescriptor<AvoidedExercise>()).map(\.exerciseID) == ["Plank"])
        #expect(try reopened.fetch(FetchDescriptor<SteadinessAnswer>()).map(\.workoutExerciseID) == [exercise.id])
        #expect(try reopened.fetchCount(FetchDescriptor<Workout>()) == old.workouts.count)
        #expect(try reopened.fetchCount(FetchDescriptor<Routine>()) == old.routines.count + 1)
    }

    private struct Contents {
        var workouts: [ChalkBackup.WorkoutRecord]
        var routines: [ChalkBackup.RoutineRecord]
        var custom: [ChalkBackup.CustomExerciseRecord]
        var preferences: [ChalkBackup.PreferenceRecord]
    }

    /// Uses only the version 1 schema, and lets go of the file before returning.
    private func writeVersion1(at url: URL) throws -> Contents {
        let schema = Schema(versionedSchema: ChalkSchemaV1.self)
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let context = ModelContext(container)
        context.autosaveEnabled = false
        try TestStore.fillVersion1Fields(context)
        let contents = Contents(
            workouts: try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
                .map(ChalkBackup.WorkoutRecord.init),
            routines: try RoutineStore(context: context).all().map(ChalkBackup.RoutineRecord.init),
            custom: try context.fetch(FetchDescriptor<CustomExercise>()).map(ChalkBackup.CustomExerciseRecord.init),
            preferences: try context.fetch(FetchDescriptor<ExercisePreference>(sortBy: [SortDescriptor(\.exerciseID)]))
                .map(ChalkBackup.PreferenceRecord.init))
        #expect(contents.workouts.count == 2 && contents.routines.count == 2)
        #expect(contents.custom.count == 1 && contents.preferences.count == 2)
        return contents
    }
}
