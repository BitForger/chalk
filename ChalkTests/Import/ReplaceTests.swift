import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

/// Replacing happens in another context while the app's own context still holds the old models.
/// These run in the app because the result depends on the iOS version.
@MainActor @Suite struct ReplaceTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "chalk-replace-\(UUID())", directoryHint: .isDirectory)
    let container: ModelContainer
    let session: WorkoutSessionStore
    let library: ExerciseLibrary
    let transfer: TransferStore
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        container = try ChalkStore.container(at: folder.appending(path: "Chalk.store"))
        session = try WorkoutSessionStore(context: container.mainContext)
        library = try ExerciseLibrary(context: container.mainContext)
        transfer = TransferStore(container: container, safetyCopies: SafetyCopies(folder: folder.appending(path: "Copies")))
    }

    @discardableResult
    private func log(_ title: String, reps: Int, day: Double) throws -> Workout {
        let start = Date(timeIntervalSinceReferenceDate: day * 86_400)
        let workout = try session.startEmpty(title: title, at: start)
        let exercise = try session.addExercise(squat, to: workout)
        try session.edit(workout) { _ in exercise.orderedSets[0].reps = reps }
        try session.setCompleted(true, exercise.orderedSets[0], at: start + 60)
        return try session.finish(at: start + 120)
    }

    private func replace(with backup: ChalkBackup) async throws {
        try session.saveIfNeeded()
        _ = try await transfer.restore(backup, mode: .replace, ownWorkoutID: session.active?.id)
        try session.reload()
        try library.reload()
    }

    /// What a fresh launch would read.
    private func stored() throws -> [String] { try titles(ModelContext(container)) }

    /// Titles with reps, so changed values and lost sets show up as well.
    private func titles(_ context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])).map { workout in
            let reps = workout.orderedExercises.flatMap(\.orderedSets).map { "\($0.reps ?? -1)" }
            return "\(workout.title) \(reps.joined(separator: ","))"
        }
    }

    @Test func loadedModelsDoNotSurviveAReplace() async throws {
        let kept = try log("Kept", reps: 5, day: 1)
        try library.setNote("Old note", for: squat.id)
        let backup = try await transfer.backup()
        // Everything below is loaded in the app's context when the backup comes back.
        try session.edit(kept) { $0.title = "Changed"; $0.orderedExercises[0].orderedSets[0].reps = 9 }
        try session.addSet(to: kept.orderedExercises[0])
        try log("Later", reps: 3, day: 2)
        try library.setNote("New note", for: squat.id)
        #expect(try titles(session.context) == ["Changed 9,9", "Later 3"])

        try await replace(with: backup)
        #expect(try titles(session.context) == ["Kept 5"])
        #expect(library.note(for: squat.id) == "Old note")

        // Carry on as usual. Every save must work, and nothing old may return.
        try library.setNote("Newest", for: squat.id)
        try log("After", reps: 8, day: 3)
        #expect(try stored() == ["Kept 5", "After 8"])
        #expect(try titles(session.context) == ["Kept 5", "After 8"])
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<ExercisePreference>()) == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WorkoutSet>()) == 2)
    }

    /// Apple Health may answer after the workout it was asked to record has been replaced.
    @Test func aLateHealthRecordDoesNoHarm() async throws {
        let backup = try await transfer.backup()
        let old = try log("Old", reps: 5, day: 1)
        try await replace(with: backup)
        #expect(try stored() == [])

        // Reading its sets would crash, which is why `opensTransferFiles()` takes every screen away first.
        try session.setHealthKitID(UUID(), for: old)
        try log("After", reps: 8, day: 3)
        #expect(try stored() == ["After 8"])
    }

    @Test func anActiveWorkoutStopsAReplaceAndGoesOn() async throws {
        try log("Old", reps: 5, day: 1)
        let backup = try await transfer.backup()
        let active = try session.startEmpty(title: "Now", at: Date(timeIntervalSinceReferenceDate: 9 * 86_400))
        let exercise = try session.addExercise(squat, to: active)
        await #expect(throws: TransferError.workoutInProgress) { try await replace(with: backup) }
        #expect(session.active === active)
        try session.setCompleted(true, exercise.orderedSets[0])
        try session.finish()
        #expect(try stored() == ["Old 5", "Now -1"])

        // Finished and still loaded, it goes with the rest.
        try await replace(with: backup)
        #expect(session.active == nil)
        try log("After", reps: 8, day: 10)
        #expect(try stored() == ["Old 5", "After 8"])
    }

    @Test func mergingAnActiveWorkoutMakesItUsable() async throws {
        let first = try session.startEmpty(title: "Now", at: Date(timeIntervalSinceReferenceDate: 86_400))
        try session.addExercise(squat, to: first)
        let backup = try await transfer.backup()
        try session.discard()
        try session.saveIfNeeded()
        _ = try await transfer.restore(backup, mode: .merge)
        try session.reload()
        let active = try #require(session.active)
        try session.edit(active) { $0.orderedExercises[0].orderedSets[0].reps = 6 }
        try session.setCompleted(true, active.orderedExercises[0].orderedSets[0])
        try session.finish()
        #expect(try stored() == ["Now 6"])
    }
}
