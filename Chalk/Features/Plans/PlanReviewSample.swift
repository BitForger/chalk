#if DEBUG
import ChalkCore
import Foundation
import SwiftData

/// A plan followed for over 8 weeks, for UI tests and previews. `-plan-review-sample` adds it, and
/// `-plan-review-main-lifts` adds one with nothing to swap. Both only work with `-in-memory`.
enum PlanReviewSample {
    static func fillIfAsked(_ context: ModelContext) throws {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-in-memory") else { return }
        let mainLiftsOnly = arguments.contains("-plan-review-main-lifts")
        guard mainLiftsOnly || arguments.contains("-plan-review-sample") else { return }
        try add(to: context, mainLiftsOnly: mainLiftsOnly)
    }

    /// Stores the plan and 26 workouts of it, the first 57 days ago.
    @discardableResult
    static func add(to context: ModelContext, mainLiftsOnly: Bool = false, now: Date = .now) throws -> TrainingPlan {
        let catalog = ExerciseCatalog.bundled
        var request = PlanRequest()
        request.equipment = EquipmentPreset.fullGym.equipment
        var proposal = PlanBuilder().proposal(for: request, avoiding: [])
        if mainLiftsOnly {
            let lifts = ["Barbell_Squat", "Barbell_Bench_Press_-_Medium_Grip", "Barbell_Deadlift"].map {
                PlanProposal.Exercise(exerciseID: $0, sets: 3, repsLower: 6, repsUpper: 10)
            }
            proposal = PlanProposal(
                name: "Big Lifts", request: request, days: [.init(name: "Full Body", exercises: lifts)])
        }
        let store = PlanStore(context: context)
        let plan = try store.create(proposal) { catalog[$0]?.name }
        let routines = try store.routines(of: plan)

        let count = 26
        for index in 0..<count {
            let routine = routines[index % routines.count]
            let daysAgo = 57 - Double(index) * 55 / Double(count - 1)
            let start = now.addingTimeInterval(-daysAgo * 86_400)
            let workout = Workout(title: routine.name, startedAt: start, endedAt: start.addingTimeInterval(2_700))
            workout.routineID = routine.id
            context.insert(workout)
            for (position, source) in routine.orderedExercises.enumerated() {
                let exercise = WorkoutExercise(
                    exerciseID: source.exerciseID, exerciseName: source.exerciseName, sortIndex: position)
                workout.append(exercise)
                let tracking = catalog[source.exerciseID]?.tracking
                for (setIndex, target) in source.orderedSets.enumerated() {
                    let set = WorkoutSet(
                        sortIndex: setIndex, completedAt: start.addingTimeInterval(Double(position * 4 + setIndex + 1) * 120))
                    (set.targetRepsLower, set.targetRepsUpper) = (target.targetRepsLower, target.targetRepsUpper)
                    if tracking == .duration {
                        set.durationSeconds = 30
                    } else {
                        set.reps = (target.targetRepsLower ?? 8) + 1
                        // The first lift of each day goes up; the rest stay where they are.
                        if tracking == .weightAndReps {
                            set.weightKilograms = position == 0 ? 40 + Double(index / 4) * 2.5 : 20
                        }
                    }
                    exercise.append(set)
                }
            }
        }
        try context.save()
        return plan
    }
}
#endif
