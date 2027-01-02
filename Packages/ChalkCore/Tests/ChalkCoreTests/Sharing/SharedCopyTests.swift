import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct SharedCopyTests {
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let container: ModelContainer

    init() throws {
        container = try ChalkStore.inMemory()
        // As in the app. Otherwise a slow machine can save an edit before the test does.
        container.mainContext.autosaveEnabled = false
    }

    private var context: ModelContext { container.mainContext }

    @discardableResult
    private func add(
        _ title: String, day: Double = 0, id: UUID = UUID(), exerciseID: String = "Barbell_Squat",
        isFinished: Bool = true, in context: ModelContext? = nil
    ) throws -> Workout {
        let context = context ?? self.context
        let started = Self.start.addingTimeInterval(day * 86_400)
        let workout = Workout(
            title: title, startedAt: started, endedAt: isFinished ? started.addingTimeInterval(3_600) : nil)
        workout.id = id
        context.insert(workout)
        let exercise = WorkoutExercise(exerciseID: exerciseID, exerciseName: "Logged Name")
        workout.append(exercise)
        exercise.append(WorkoutSet(weightKilograms: 100, reps: 5, completedAt: started))
        try context.save()
        return workout
    }

    private func titles(_ copies: [SharedCopy]) throws -> [String] {
        try copies.map { try SharedWorkout(data: $0.data).title }
    }

    // MARK: Privacy

    /// Every key of the JSON, at any depth.
    private func keys(in value: Any) -> Set<String> {
        switch value {
        case let object as [String: Any]:
            object.reduce(into: Set(object.keys)) { $0.formUnion(keys(in: $1.value)) }
        case let list as [Any]: list.reduce(into: []) { $0.formUnion(keys(in: $1)) }
        default: []
        }
    }

    @Test func nothingPrivateIsShared() async throws {
        let custom = CustomExercise(name: "Sled Push")
        context.insert(custom)
        let workout = try add("Legs", exerciseID: custom.exerciseID)
        let exercise = workout.orderedExercises[0]
        exercise.supersetID = UUID()
        let set = exercise.orderedSets[0]
        (set.durationSeconds, set.distanceMeters) = (60, 20)
        try context.save()
        let before = try await SharedCopy.all(in: container)

        let (healthKitID, routineID) = (UUID(), UUID())
        workout.notes = "SECRET workout"
        workout.healthKitID = healthKitID
        workout.healthRecorder = .watch
        workout.routineID = routineID
        workout.importID = "SECRET import"
        exercise.notes = "SECRET exercise"
        set.rpe = 7.5
        (set.targetRepsLower, set.targetRepsUpper) = (6177, 6188)
        custom.instructions = "SECRET instructions"
        let preference = ExercisePreference(exerciseID: custom.exerciseID)
        preference.note = "SECRET preference"
        context.insert(preference)
        (workout.isLighter, workout.timeLimitMinutes, workout.wasShortened) = (true, 6199, true)
        workout.removedData = Data("SECRET removed".utf8)
        exercise.isSteady = false
        try context.save()

        let after = try await SharedCopy.all(in: container)
        #expect(after == before, "Private values must not even cause an upload")
        let data = try #require(after.first?.data)
        let json = try #require(String(data: data, encoding: .utf8))
        for value in ["SECRET", "7.5", "6177", "6188", "6199", healthKitID.uuidString, routineID.uuidString] {
            #expect(!json.localizedCaseInsensitiveContains(value), "\(value)")
        }
        // Everything there is, so that a new key has to be allowed here on purpose.
        #expect(try keys(in: JSONSerialization.jsonObject(with: data)) == [
            "id", "title", "startedAt", "endedAt", "exercises",
            "exerciseID", "name", "trackingRaw", "primaryMusclesRaw", "supersetID", "sets",
            "kindRaw", "weightKilograms", "reps", "durationSeconds", "distanceMeters",
        ])
    }

    // MARK: Reading

    @Test func copiesFinishedWorkoutsNewestFirst() async throws {
        try add("Middle", day: 2)
        try add("Newest", day: 3)
        try add("Oldest", day: 1)
        try add("In progress", day: 4, isFinished: false)
        let copies = try await SharedCopy.all(in: container)
        #expect(try titles(copies) == ["Newest", "Middle", "Oldest"])
        for copy in copies { #expect(try SharedWorkout(data: copy.data).id == copy.id) }
    }

    @Test func seesOnlyWhatIsStored() async throws {
        let workout = try add("Stored")
        workout.title = "Not saved yet"
        #expect(try await titles(SharedCopy.all(in: container)) == ["Stored"])
        try context.save()
        #expect(try await titles(SharedCopy.all(in: container)) == ["Not saved yet"])
    }

    @Test func theDigestFollowsTheContents() async throws {
        let edited = try add("Edited", day: 2)
        try add("Untouched", day: 1)
        let before = try await SharedCopy.all(in: container)
        #expect(try await SharedCopy.all(in: container) == before)

        edited.orderedExercises[0].orderedSets[0].reps = 6
        try context.save()
        let after = try await SharedCopy.all(in: container)
        #expect(after[0].digest != before[0].digest)
        #expect(after[1] == before[1])
    }

    @Test func theDigestIsTheSHA256OfTheData() throws {
        let copy = try SharedCopy(SharedWorkout(
            id: #require(UUID(uuidString: "6F1C8C1E-3E0B-4A55-9C1B-0D3C4C0F2A11")), title: "Legs",
            startedAt: Self.start, endedAt: Self.start, exercises: []))
        #expect(String(decoding: copy.data, as: UTF8.self) == """
            {"endedAt":800000000,"exercises":[],"id":"6F1C8C1E-3E0B-4A55-9C1B-0D3C4C0F2A11",\
            "startedAt":800000000,"title":"Legs"}
            """)
        #expect(copy.digest == "cec17fafd3c5ce2eb2eadc0644c41db7e954fa762dc0f3821d3d4a6bb109f3bb")
    }

    @Test func customExercisesKeepTheirNameEvenWhenDeleted() async throws {
        let custom = CustomExercise(name: "Sled Push")
        custom.trackingRaw = TrackingStyle.bodyweightReps.rawValue
        custom.primaryMusclesRaw = [Muscle.glutes.rawValue]
        context.insert(custom)
        try add("Legs", exerciseID: custom.exerciseID)
        var copy = try #require(await SharedCopy.all(in: container).first)
        var exercise = try SharedWorkout(data: copy.data).exercises[0]
        #expect(exercise.name == "Sled Push")
        #expect(exercise.tracking == .bodyweightReps)
        #expect(exercise.primaryMuscles == [.glutes])

        context.delete(custom)
        try context.save()
        copy = try #require(await SharedCopy.all(in: container).first)
        exercise = try SharedWorkout(data: copy.data).exercises[0]
        #expect(exercise.name == "Logged Name")
    }

    @Test func workoutsWithTheSameIDGiveOneCopy() async throws {
        let id = UUID()
        let workouts: [(title: String, day: Double, isFinished: Bool)] = [
            ("A", 1, true), ("B", 1, true), ("C", 0, true), ("Unfinished", 2, false),
        ]
        var results: [[SharedCopy]] = []
        for order in [workouts, workouts.reversed()] {
            let container = try ChalkStore.inMemory()
            for workout in order {
                try add(
                    workout.title, day: workout.day, id: id, isFinished: workout.isFinished, in: container.mainContext)
            }
            results.append(try await SharedCopy.all(in: container))
        }
        #expect(results[0].count == 1)
        #expect(results[0] == results[1])
        #expect(try titles(results[0]) != ["C"], "The newest counts")
    }

    @Test func stopsWhenCancelled() async throws {
        try add("Legs")
        let task = Task { [container] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await SharedCopy.all(in: container)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
