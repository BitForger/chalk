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
        let sessions = 40
        /// Goes up a little with every workout.
        func weight(of lift: Int, in session: Int) -> Double {
            ((lifts[lift].start + lifts[lift].step * Double(session)) / 2.5).rounded() * 2.5
        }
        var routineIDs: [UUID] = []

        for (index, plan) in plans.enumerated() {
            let routine = Routine(name: plan.0, sortIndex: index)
            context.insert(routine)
            routineIDs.append(routine.id)
            for (position, lift) in plan.1.enumerated() {
                let id = lifts[lift].id
                let exercise = RoutineExercise(exerciseID: id, exerciseName: catalog[id]?.name ?? id, sortIndex: position)
                exercise.routine = routine
                for set in 0..<3 {
                    RoutineSet(sortIndex: set, weightKilograms: weight(of: lift, in: sessions), targetRepsLower: 5,
                        targetRepsUpper: 5
                    ).exercise = exercise
                }
            }
        }

        for session in 0..<sessions {
            let daysAgo = Double((sessions - session) * 14) / 5
            let start = now.addingTimeInterval(-daysAgo * 86_400)
            let plan = plans[session % 2]
            let workout = Workout(title: plan.0, startedAt: start, endedAt: start.addingTimeInterval(3_300))
            workout.routineID = routineIDs[session % 2]
            context.insert(workout)
            for (position, lift) in plan.1.enumerated() {
                let id = lifts[lift].id
                let exercise = WorkoutExercise(exerciseID: id, exerciseName: catalog[id]?.name ?? id, sortIndex: position)
                exercise.workout = workout
                let weight = weight(of: lift, in: session)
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

    /// Adds a plan of one day, done once before, so the live workout has advice to show: the squat reached the
    /// top without feeling steady, and the bench press is ready for more weight. Does nothing if a plan exists.
    @MainActor
    public static func fillPlan(_ context: ModelContext, catalog: ExerciseCatalog = .bundled, now: Date = .now) throws {
        guard try context.fetchCount(FetchDescriptor<TrainingPlan>()) == 0 else { return }
        let done: [(id: String, weight: Double, reps: Int, isSteady: Bool?)] = [
            ("Barbell_Squat", 60, 10, false),
            ("Barbell_Bench_Press_-_Medium_Grip", 40, 10, true),
        ]
        let day = PlanProposal.Day(name: "Plan Day", exercises: done.map {
            .init(exerciseID: $0.id, sets: 3, repsLower: 6, repsUpper: 10)
        })
        let plans = PlanStore(context: context)
        let plan = try plans.create(PlanProposal(name: "Sample Plan", request: PlanRequest(), days: [day])) {
            catalog[$0]?.name
        }

        let start = now.addingTimeInterval(-3 * 86_400)
        let workout = Workout(title: day.name, startedAt: start, endedAt: start.addingTimeInterval(2_700))
        workout.routineID = plan.routineIDs.first
        context.insert(workout)
        for (position, entry) in done.enumerated() {
            let exercise = WorkoutExercise(
                exerciseID: entry.id, exerciseName: catalog[entry.id]?.name ?? entry.id, sortIndex: position)
            workout.append(exercise)
            for index in 0..<3 {
                let set = WorkoutSet(
                    sortIndex: index, weightKilograms: entry.weight, reps: entry.reps,
                    completedAt: start.addingTimeInterval(Double(position * 3 + index + 1) * 180))
                (set.targetRepsLower, set.targetRepsUpper) = (6, 10)
                exercise.append(set)
            }
            if let isSteady = entry.isSteady {
                context.insert(SteadinessAnswer(workoutExerciseID: exercise.id, isSteady: isSteady))
            }
        }
        try context.save()
    }
}
#endif
