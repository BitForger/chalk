import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct StatisticsReaderTests {
    let container: ModelContainer
    let store: WorkoutSessionStore
    let reader: StatisticsReader
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    init() throws {
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
        reader = StatisticsReader(container: container)
    }

    private func logSquat() throws -> Workout {
        let workout = try store.startEmpty(title: "Legs")
        let exercise = try store.addExercise(squat, to: workout)
        try store.edit(workout) { _ in
            WorkoutSet(sortIndex: 1, weightKilograms: 100, reps: 5, completedAt: .now).exercise = exercise
            let warmUp = exercise.orderedSets[0]
            (warmUp.kind, warmUp.weightKilograms, warmUp.reps, warmUp.completedAt) = (.warmUp, 200, 5, .now)
        }
        return workout
    }

    @Test func followsFinishEditAndDelete() async throws {
        let workout = try logSquat()
        #expect(try await reader.workouts().isEmpty, "A workout in progress must not count")
        #expect(try await reader.history(for: squat.id).sessions.isEmpty)

        try store.finish()
        var logged = try await reader.workouts()
        #expect(logged.map(\.title) == ["Legs"])
        #expect(logged[0].setCount == 1, "Warm-ups must not count")
        #expect(logged[0].volumeKilograms == 500)
        #expect(try await reader.history(for: squat.id).records[.heaviestWeight]?.value == 100)

        try store.edit(workout) { $0.orderedExercises[0].orderedSets[1].weightKilograms = 110 }
        logged = try await reader.workouts()
        #expect(logged[0].volumeKilograms == 550)

        try store.delete(workout)
        #expect(try await reader.workouts().isEmpty)
    }

    @Test func agreesWithSharedCalculations() async throws {
        try SampleData.fill(container.mainContext)
        let history = WorkoutHistory(context: container.mainContext)
        let logged = try await reader.workouts()
        #expect(logged.map(\.volumeKilograms).reversed() == (try history.finished().map(\.totalVolumeKilograms)))
        let records = try history.records(for: squat.id)
        let squats = try await reader.history(for: squat.id)
        #expect(squats.records.mapValues(\.value) == records.values)
        #expect(ExerciseHistory.all(in: logged)[squat.id] == squats)
    }

    @Test func handlesThousandsOfWorkouts() async throws {
        let folder = URL.temporaryDirectory.appending(path: "ChalkStatistics-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Test.store")
        let count = 1_500
        let now = Date.now
        let context = ModelContext(try ChalkStore.container(at: url))
        for index in 0..<count {
            let start = now.addingTimeInterval(-Double(index) * 86_400)
            let workout = Workout(startedAt: start, endedAt: start.addingTimeInterval(3600))
            context.insert(workout)
            for position in 0..<4 {
                let exercise = WorkoutExercise(exerciseID: "exercise\(position)", exerciseName: "", sortIndex: position)
                exercise.workout = workout
                for set in 0..<4 {
                    WorkoutSet(sortIndex: set, weightKilograms: 100, reps: 5, completedAt: start).exercise = exercise
                }
            }
        }
        try context.save()

        let clock = ContinuousClock()
        var overview: TrainingOverview?
        let fresh = StatisticsReader(container: try ChalkStore.container(at: url))
        let elapsed = try await clock.measure {
            overview = try await fresh.overview(primaryMuscles: [:], now: now, calendar: .current)
        }
        print("Overview of \(count) workouts took \(elapsed)")
        #expect(overview?.days.values.map(\.count).reduce(0, +) == count)
        #expect(overview?.exercises["exercise0"]?.sessions.count == count)
        #expect(elapsed < .seconds(15), "Took \(elapsed)")
    }
}
