import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// The migration plan an earlier version of the store shipped with.
private protocol Shipped: SchemaMigrationPlan {}

private enum Shipped1: Shipped {
    static var schemas: [any VersionedSchema.Type] { [ChalkSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

private enum Shipped2: Shipped {
    static var schemas: [any VersionedSchema.Type] { [ChalkSchemaV1.self, ChalkSchemaV2.self] }
    static var stages: [MigrationStage] { Array(ChalkMigrationPlan.stages.prefix(1)) }
}

private enum Shipped3: Shipped {
    static var schemas: [any VersionedSchema.Type] { [ChalkSchemaV1.self, ChalkSchemaV2.self, ChalkSchemaV3.self] }
    static var stages: [MigrationStage] { Array(ChalkMigrationPlan.stages.prefix(2)) }
}

/// A store written by any version that shipped opens with everything in its place.
@MainActor @Suite final class MigrationTests {
    private let folder = FileManager.default.temporaryDirectory
        .appending(path: "chalk-migration-\(UUID())", directoryHint: .isDirectory)
    private var url: URL { folder.appending(path: "Chalk.store") }

    private let (workoutID, squatID, planID, routineID, superset) = (UUID(), UUID(), UUID(), UUID(), UUID())
    private func date(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Writes with the models of that version only, and lets go of the file before returning.
    private func write(version: Int, _ change: (ModelContext) throws -> Void) throws {
        let (type, plan): (any VersionedSchema.Type, any SchemaMigrationPlan.Type) = switch version {
        case 1: (ChalkSchemaV1.self, Shipped1.self)
        case 2: (ChalkSchemaV2.self, Shipped2.self)
        case 3: (ChalkSchemaV3.self, Shipped3.self)
        default: (ChalkSchemaV4.self, ChalkMigrationPlan.self)
        }
        let schema = Schema(versionedSchema: type)
        let context = ModelContext(try ModelContainer(
            for: schema, migrationPlan: version == 4 ? nil : plan,
            configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)))
        context.autosaveEnabled = false
        try change(context)
        try context.save()
    }

    private func fillVersion1(_ context: ModelContext) {
        let workout = ChalkSchemaV1.Workout(title: "Push", startedAt: date(700_000_000.123456), endedAt: date(700_003_600))
        workout.id = workoutID
        workout.notes = "Line one\nLine two 💪"
        workout.routineID = routineID
        workout.importID = "strong:1"
        workout.healthKitID = superset
        workout.healthRecorderRaw = "watch"
        context.insert(workout)
        let exercise = ChalkSchemaV1.WorkoutExercise(exerciseID: "Barbell_Squat", exerciseName: "Squat", sortIndex: 3)
        exercise.id = squatID
        exercise.supersetID = superset
        exercise.notes = "Belt"
        workout.exercises = [exercise]
        let set = ChalkSchemaV1.WorkoutSet(
            sortIndex: 2, kind: .drop, weightKilograms: 102.05828325, reps: 5, durationSeconds: 33.3,
            distanceMeters: 1609.344, completedAt: date(700_000_100.5))
        (set.targetRepsLower, set.targetRepsUpper, set.rpe) = (4, 6, 8.5)
        exercise.sets = [set]

        let routine = ChalkSchemaV1.Routine(name: "Legs", sortIndex: 7)
        routine.id = routineID
        routine.notes = "Slowly"
        routine.createdAt = date(1.5)
        context.insert(routine)
        let planned = ChalkSchemaV1.RoutineExercise(exerciseID: "Plank", exerciseName: "Plank", sortIndex: 1)
        planned.supersetID = superset
        planned.notes = "Tight"
        routine.exercises = [planned]
        let target = ChalkSchemaV1.RoutineSet(
            sortIndex: 1, kind: .warmUp, weightKilograms: 0.1, targetRepsLower: 1, targetRepsUpper: 2)
        (target.durationSeconds, target.distanceMeters) = (60, 5)
        planned.sets = [target]

        let custom = ChalkSchemaV1.CustomExercise(name: "Sled Push")
        custom.primaryMusclesRaw = ["quadriceps", "from the future"]
        context.insert(custom)
        let preference = ChalkSchemaV1.ExercisePreference(exerciseID: "Plank")
        (preference.isFavorite, preference.restSeconds, preference.note) = (true, 95.5, "Elbows")
        preference.updatedAt = date(10)
        context.insert(preference)
    }

    private func fillVersion2(_ context: ModelContext) {
        let plan = ChalkSchemaV2.TrainingPlan(name: "Kept", sortIndex: 4)
        plan.id = planID
        plan.routineIDStrings = [routineID.uuidString]
        plan.requestData = try? JSONEncoder().encode(PlanRequest())
        plan.sharedID = superset
        plan.createdAt = date(2.5)
        context.insert(plan)
        // One with settings already and one without. Sync could make two records for one item.
        for id in ["Plank", "Pullups", "Pullups"] { context.insert(ChalkSchemaV2.AvoidedExercise(exerciseID: id)) }
        for (isSteady, seconds) in [(false, 20.0), (true, 10)] {
            context.insert(ChalkSchemaV2.SteadinessAnswer(
                workoutExerciseID: squatID, isSteady: isSteady, answeredAt: date(seconds)))
        }
        // About something that is gone.
        context.insert(ChalkSchemaV2.SteadinessAnswer(workoutExerciseID: UUID(), isSteady: true))
    }

    private func fillVersion3(_ context: ModelContext) {
        for (minutes, seconds) in [(30, 20.0), (15, 10)] {
            let adjustment = ChalkSchemaV3.WorkoutAdjustment(
                workoutID: workoutID, isLighter: true, minutes: minutes, createdAt: date(seconds))
            (adjustment.wasShortened, adjustment.removedData) = (true, Data("\(minutes)".utf8))
            context.insert(adjustment)
        }
        for seconds in [40.0, 30] {
            let review = ChalkSchemaV3.PlanReview(planID: planID, reviewedAt: date(seconds))
            review.planChangedAt = date(seconds - 5)
            context.insert(review)
        }
    }

    private func expectVersion1(in context: ModelContext) throws {
        let workout = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        #expect(workout.id == workoutID && workout.title == "Push" && workout.notes == "Line one\nLine two 💪")
        #expect(workout.startedAt == date(700_000_000.123456) && workout.endedAt == date(700_003_600))
        #expect(workout.routineID == routineID && workout.importID == "strong:1")
        #expect(workout.healthKitID == superset && workout.healthRecorder == .watch)
        let exercise = try #require(workout.orderedExercises.first)
        #expect(exercise.id == squatID && exercise.exerciseID == "Barbell_Squat" && exercise.exerciseName == "Squat")
        #expect(exercise.supersetID == superset && exercise.notes == "Belt" && exercise.sortIndex == 3)
        let set = try #require(exercise.orderedSets.first)
        #expect(set.kind == .drop && set.sortIndex == 2 && set.completedAt == date(700_000_100.5))
        #expect((set.weightKilograms, set.reps, set.rpe) == (102.05828325, 5, 8.5))
        #expect((set.durationSeconds, set.distanceMeters) == (33.3, 1609.344))
        #expect((set.targetRepsLower, set.targetRepsUpper) == (4, 6))

        let routine = try #require(try RoutineStore(context: context).all().first)
        #expect(routine.id == routineID && routine.name == "Legs" && routine.notes == "Slowly")
        #expect(routine.sortIndex == 7 && routine.createdAt == date(1.5) && routine.goal == nil)
        let planned = try #require(routine.orderedExercises.first)
        #expect(planned.exerciseID == "Plank" && planned.supersetID == superset && planned.notes == "Tight")
        let target = try #require(planned.orderedSets.first)
        #expect(target.kind == .warmUp && target.weightKilograms == 0.1 && target.start == nil)
        #expect((target.targetRepsLower, target.targetRepsUpper) == (1, 2))
        #expect((target.durationSeconds, target.distanceMeters) == (60, 5))

        #expect(try context.fetch(FetchDescriptor<CustomExercise>()).map(\.primaryMusclesRaw)
            == [["quadriceps", "from the future"]])
        let plank = try #require(try context.fetch(FetchDescriptor<ExercisePreference>()).first { $0.exerciseID == "Plank" })
        #expect(plank.isFavorite && plank.restSeconds == 95.5 && plank.note == "Elbows" && plank.updatedAt == date(10))
    }

    private func expectSideRecords(version: Int, in context: ModelContext) throws {
        let exercise = try #require(try context.fetch(FetchDescriptor<WorkoutExercise>()).first)
        #expect(exercise.isSteady == (version >= 2 ? false : nil))
        let library = try ExerciseLibrary(context: context)
        #expect(library.avoidedIDs == (version >= 2 ? ["Plank", "Pullups"] : []))
        #expect(try context.fetchCount(FetchDescriptor<ExercisePreference>()) == (version >= 2 ? 2 : 1))
        if version >= 2 {
            let plan = try #require(try PlanStore(context: context).all().first)
            #expect(plan.id == planID && plan.name == "Kept" && plan.sortIndex == 4 && plan.createdAt == date(2.5))
            #expect(plan.routineIDs == [routineID] && plan.request == PlanRequest() && plan.sharedID == superset)
            #expect(plan.reviewedAt == (version >= 3 ? date(40) : nil))
            #expect(plan.rewrittenAt == (version >= 3 ? date(35) : nil))
        }
        let workout = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        #expect(workout.adjustment
            == (version >= 3 ? SessionAdjustment(isLighter: true, minutes: 30, wasShortened: true) : nil))
        #expect(workout.removedData == (version >= 3 ? Data("30".utf8) : nil))
    }

    /// - Parameter versions: The ones that had the store in turn, as installed updates would.
    @Test(arguments: [[1], [2], [3], [1, 2, 3], [1, 3]])
    func anEarlierStoreOpensWithEverythingInItsPlace(versions: [Int]) throws {
        var filled = 0
        for version in versions {
            try write(version: version) { context in
                if filled < 1 { fillVersion1(context) }
                if filled < 2, version >= 2 { fillVersion2(context) }
                if filled < 3, version >= 3 { fillVersion3(context) }
            }
            filled = version
        }
        // The second time nothing is left to do.
        for _ in 1...2 {
            let container = try ChalkStore.container(at: url)
            try expectVersion1(in: container.mainContext)
            try expectSideRecords(version: filled, in: container.mainContext)
        }
    }

    /// As when the app is closed after the values were moved and before the store has its new version.
    @Test func anInterruptedMigrationCarriesOn() throws {
        try write(version: 3) { context in
            fillVersion1(context)
            fillVersion2(context)
            fillVersion3(context)
        }
        try write(version: 4) { _ in }
        try write(version: 4) { try ChalkSchemaV4.moveSideRecords(in: $0) }
        let container = try ChalkStore.container(at: url)
        try expectVersion1(in: container.mainContext)
        try expectSideRecords(version: 3, in: container.mainContext)
    }

    /// A store and a backup written by an installed version, if there are any in this folder.
    nonisolated static let shipped = ProcessInfo.processInfo.environment["CHALK_SHIPPED_STORE"].map { URL(filePath: $0) }

    @Test(.enabled(if: shipped != nil))
    func aStoreFromAnInstalledVersionHoldsWhatItsBackupSays() async throws {
        let shipped = try #require(Self.shipped)
        for name in try FileManager.default.contentsOfDirectory(atPath: shipped.path()) {
            try FileManager.default.copyItem(at: shipped.appending(path: name), to: folder.appending(path: name))
        }
        let backup = try ChalkBackup(data: Data(contentsOf: folder.appending(path: "Shipped.chalkbackup")))
        let container = try ChalkStore.container(at: url)
        let now = try await TransferStore(container: container).backup(at: backup.createdAt)
        func text(_ records: some Encodable) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            // Older files say nothing where the store now says no.
            return String(decoding: try encoder.encode(records), as: UTF8.self)
                .replacing(/"(isLighter|isAvoided)":false,|,"wasShortened":false/, with: "")
        }
        #expect(try text(now.workouts) == text(backup.workouts))
        #expect(try text(now.routines) == text(backup.routines))
        #expect(try text(now.plans) == text(backup.plans))
        #expect(try text(now.exercisePreferences) == text(backup.exercisePreferences.sorted { $0.exerciseID < $1.exerciseID }))
        #expect(now.customExercises == backup.customExercises)
        #expect(now.workouts.contains { $0.isLighter == true && $0.exercises.contains { $0.isSteady == false } })
        #expect(now.workouts.contains { $0.timeLimitMinutes == 15 && $0.removedData != nil })
        #expect(now.plans.contains { $0.reviewedAt != nil && $0.rewrittenAt != nil })
    }
}
