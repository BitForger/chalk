import ChalkCore
import Foundation
import SwiftData
@testable import Chalk

/// An empty in-memory store with shortcuts for logging finished workouts.
@MainActor
struct HistoryTestStore {
    static let squat = "Barbell_Squat"
    static let bench = "Barbell_Bench_Press_-_Medium_Grip"
    static let day0 = Date(timeIntervalSince1970: 1_700_000_000)

    let container: ModelContainer
    let session: WorkoutSessionStore
    let library: ExerciseLibrary

    init() throws {
        container = try ChalkStore.inMemory()
        session = try WorkoutSessionStore(context: container.mainContext)
        library = try ExerciseLibrary(context: container.mainContext)
    }

    /// Logs a one-hour workout, `day` days after the first.
    @discardableResult
    func log(
        _ title: String = "", day: Double = 0, exercises: [(id: String, sets: [WorkoutSet])], finished: Bool = true
    ) throws -> Workout {
        let start = Self.day0.addingTimeInterval(day * 86_400)
        let workout = Workout(title: title, startedAt: start, endedAt: finished ? start.addingTimeInterval(3600) : nil)
        container.mainContext.insert(workout)
        var minute = 0.0
        for (index, entry) in exercises.enumerated() {
            let name = library.definition(for: entry.id)?.name ?? "Deleted Exercise"
            let exercise = WorkoutExercise(exerciseID: entry.id, exerciseName: name, sortIndex: index)
            exercise.workout = workout
            for (setIndex, set) in entry.sets.enumerated() {
                minute += 1
                set.sortIndex = setIndex
                set.completedAt = start.addingTimeInterval(minute * 60)
                set.exercise = exercise
            }
        }
        try container.mainContext.save()
        return workout
    }

    func lift(_ kilograms: Double, _ reps: Int, _ kind: SetKind = .working) -> WorkoutSet {
        WorkoutSet(kind: kind, weightKilograms: kilograms, reps: reps)
    }

    func draft(_ workout: Workout, unit: WeightUnit = .kilograms) -> WorkoutDraft {
        WorkoutDraft(workout, library: library, weightUnit: unit, distanceUnit: .kilometers)
    }

    func save(_ draft: WorkoutDraft, to workout: Workout) throws {
        try draft.save(to: workout, in: session)
    }

    /// Reads what is really stored, through a separate context.
    func stored(_ workout: Workout) throws -> Workout? {
        let id = workout.id
        return try ModelContext(container).fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })).first
    }
}
