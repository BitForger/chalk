import Foundation
import Testing
@testable import ChalkCore

@MainActor @Suite struct SharedWorkoutTests {
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000.123)
    let squat = ExerciseCatalog.bundled["Barbell_Squat"]!

    private func exercise(
        _ sets: WorkoutSet..., id: String = "Barbell_Squat", name: String = "Logged Name"
    ) -> WorkoutExercise {
        let exercise = WorkoutExercise(exerciseID: id, exerciseName: name)
        sets.enumerated().forEach { $1.sortIndex = $0; exercise.append($1) }
        return exercise
    }

    private func workout(_ exercises: WorkoutExercise..., isFinished: Bool = true) -> Workout {
        let workout = Workout(
            title: "Legs", startedAt: Self.start, endedAt: isFinished ? Self.start.addingTimeInterval(3_600) : nil)
        exercises.enumerated().forEach { $1.sortIndex = $0; workout.append($1) }
        return workout
    }

    private func shared(_ workout: Workout) -> SharedWorkout? {
        SharedWorkout(workout) { ExerciseCatalog.bundled[$0] }
    }

    @Test func copiesWhatWasDone() throws {
        let group = UUID()
        let squats = exercise(
            WorkoutSet(kind: .warmUp, weightKilograms: 20, reps: 10, completedAt: .now),
            WorkoutSet(kind: .failure, weightKilograms: 102.5, reps: 3, completedAt: .now))
        let run = exercise(WorkoutSet(durationSeconds: 90.5, distanceMeters: 400, completedAt: .now), id: "Plank")
        (squats.supersetID, run.supersetID) = (group, group)
        let workout = workout(squats, run)

        let copy = try #require(shared(workout))
        #expect(copy.id == workout.id)
        #expect(copy.title == "Legs")
        #expect(copy.startedAt == Self.start)
        #expect(copy.endedAt == Self.start.addingTimeInterval(3_600))
        #expect(copy.exercises.map(\.exerciseID) == ["Barbell_Squat", "Plank"])
        #expect(copy.exercises.map(\.supersetID) == [group, group])
        #expect(copy.exercises[0].name == squat.name)
        #expect(copy.exercises[0].tracking == .weightAndReps)
        #expect(copy.exercises[0].primaryMuscles == [.quadriceps])
        #expect(copy.exercises[0].sets == [
            .init(kindRaw: "warmUp", weightKilograms: 20, reps: 10),
            .init(kindRaw: "failure", weightKilograms: 102.5, reps: 3),
        ])
        #expect(copy.exercises[0].sets.map(\.kind) == [.warmUp, .failure])
        #expect(copy.exercises[1].sets == [.init(kindRaw: "working", durationSeconds: 90.5, distanceMeters: 400)])
    }

    @Test func leavesOutWhatWasNotDone() throws {
        let half = exercise(
            WorkoutSet(weightKilograms: 100, reps: 5, completedAt: .now), WorkoutSet(weightKilograms: 105, reps: 5))
        let copy = try #require(shared(workout(exercise(WorkoutSet(durationSeconds: 60), id: "Plank"), half)))
        #expect(copy.exercises.map(\.exerciseID) == ["Barbell_Squat"])
        #expect(copy.exercises[0].sets.map(\.weightKilograms) == [100])

        #expect(shared(workout()) == nil)
        #expect(shared(workout(exercise(WorkoutSet(reps: 5)))) == nil)
        #expect(shared(workout(exercise(WorkoutSet(reps: 5, completedAt: .now)), isFinished: false)) == nil)
    }

    @Test func aDeletedExerciseKeepsItsNameAndStyle() throws {
        let copy = try #require(shared(workout(
            exercise(WorkoutSet(distanceMeters: 20, completedAt: .now), id: "custom.1", name: "Sled Push"),
            exercise(WorkoutSet(durationSeconds: 45, completedAt: .now), id: "custom.2", name: "Dead Hang"),
            exercise(WorkoutSet(reps: 12, completedAt: .now), id: "custom.3", name: "Hill Dips"))))
        #expect(copy.exercises.map(\.name) == ["Sled Push", "Dead Hang", "Hill Dips"])
        #expect(copy.exercises.map(\.tracking) == [.distanceAndDuration, .duration, .bodyweightReps])
        #expect(copy.exercises.allSatisfy { $0.primaryMuscles.isEmpty })
    }

    @Test func readsBackWhatWasWritten() throws {
        let copy = try #require(shared(workout(
            exercise(WorkoutSet(kind: .drop, weightKilograms: 100 / 2.2046226218, reps: 5, completedAt: .now)))))
        #expect(try SharedWorkout(data: copy.encoded()) == copy)
    }

    @Test func numbersJSONHasNoWordForSurvive() throws {
        let copy = try #require(shared(workout(exercise(
            WorkoutSet(weightKilograms: .nan, durationSeconds: .infinity, distanceMeters: -.infinity, completedAt: .now)))))
        let set = try SharedWorkout(data: copy.encoded()).exercises[0].sets[0]
        #expect(set.weightKilograms?.isNaN == true)
        #expect(set.durationSeconds == .infinity)
        #expect(set.distanceMeters == -.infinity)
    }

    /// Storage returns children in any order, and two of them can have the same index.
    @Test func theOrderOfReadingDoesNotChangeTheBytes() throws {
        let (workoutID, ids) = (UUID(), (0..<6).map { _ in UUID() })
        func data(_ order: [Int]) throws -> Data {
            let workout = Workout(title: "Legs", startedAt: Self.start, endedAt: Self.start)
            workout.id = workoutID
            for index in order {
                let exercise = WorkoutExercise(exerciseID: "custom.\(index)", exerciseName: "\(index)")
                exercise.id = ids[index]
                for reps in order {
                    let set = WorkoutSet(reps: reps, completedAt: .now)
                    set.id = ids[reps]
                    exercise.append(set)
                }
                workout.append(exercise)
            }
            return try #require(shared(workout)).encoded()
        }
        #expect(try data([0, 1, 2, 3, 4, 5]) == data([5, 2, 4, 0, 3, 1]))
    }

    @Test func aNewerChalkCanStillBeRead() throws {
        let json = """
            {"id":"6F1C8C1E-3E0B-4A55-9C1B-0D3C4C0F2A11","title":"Push","startedAt":800000000,"endedAt":800003600,
             "mood":{"face":"happy"},
             "exercises":[{"exerciseID":"New_Move","name":"New Move","trackingRaw":"calories","tempo":[3,1,1],
               "primaryMusclesRaw":["chest","serratus"],
               "sets":[{"kindRaw":"myoReps","reps":12,"weightKilograms":40,"power":250}]}]}
            """
        let workout = try SharedWorkout(data: Data(json.utf8))
        #expect(workout.title == "Push")
        let exercise = try #require(workout.exercises.first)
        #expect(exercise.name == "New Move")
        #expect(exercise.tracking == .weightAndReps)
        #expect(exercise.primaryMuscles == [.chest])
        #expect(exercise.sets.map(\.kind) == [.working])
        #expect(exercise.sets.map(\.reps) == [12])
    }

    @Test func damagedDataIsAnError() {
        #expect(throws: DecodingError.self) { try SharedWorkout(data: Data("{\"title\":\"Push\"}".utf8)) }
        #expect(throws: DecodingError.self) { try SharedWorkout(data: Data()) }
    }
}
