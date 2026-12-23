#if DEBUG
import Foundation
import SwiftData

/// Realistic data for previews, tests and trying the app in the simulator.
public enum SampleData {
    private static let lifts: [(id: String, start: Double, step: Double)] = [
        ("Barbell_Squat", 80, 1.25),
        ("Barbell_Bench_Press_-_Medium_Grip", 60, 0.625),
        ("Bent_Over_Barbell_Row", 50, 0.625),
        ("Barbell_Deadlift", 100, 1.25),
        ("Standing_Military_Press", 35, 0.5),
    ]

    /// Adds two routines and about 16 weeks of workouts. Does nothing if any workout exists.
    @MainActor
    public static func fill(_ context: ModelContext, catalog: ExerciseCatalog = .bundled, now: Date = .now) throws {
        guard try context.fetchCount(FetchDescriptor<Workout>()) == 0 else { return }
        let plans = [("Workout A", [0, 1, 2]), ("Workout B", [0, 4, 3])]

        for (index, plan) in plans.enumerated() {
            let routine = Routine(name: plan.0, sortIndex: index)
            context.insert(routine)
            for (position, lift) in plan.1.enumerated() {
                let id = lifts[lift].id
                let exercise = RoutineExercise(exerciseID: id, exerciseName: catalog[id]?.name ?? id, sortIndex: position)
                exercise.routine = routine
                for set in 0..<3 {
                    RoutineSet(sortIndex: set, weightKilograms: lifts[lift].start, targetRepsLower: 5, targetRepsUpper: 5)
                        .exercise = exercise
                }
            }
        }

        let sessions = 40
        for session in 0..<sessions {
            let daysAgo = Double((sessions - session) * 14) / 5
            let start = now.addingTimeInterval(-daysAgo * 86_400)
            let plan = plans[session % 2]
            let workout = Workout(title: plan.0, startedAt: start, endedAt: start.addingTimeInterval(3_300))
            context.insert(workout)
            for (position, lift) in plan.1.enumerated() {
                let (id, base, step) = lifts[lift]
                let exercise = WorkoutExercise(exerciseID: id, exerciseName: catalog[id]?.name ?? id, sortIndex: position)
                exercise.workout = workout
                let weight = ((base + step * Double(session)) / 2.5).rounded() * 2.5
                for set in 0..<4 {
                    let done = start.addingTimeInterval(Double(position * 4 + set + 1) * 240)
                    WorkoutSet(
                        sortIndex: set, kind: set == 0 ? .warmUp : .working,
                        weightKilograms: set == 0 ? 20 : weight,
                        reps: set == 0 ? 10 : 5 - (session + set) % 5 / 4, completedAt: done
                    ).exercise = exercise
                }
            }
        }
        try context.save()
    }
}
#endif
