import ChalkCore
import Foundation

/// Grouping rules for supersets: neighbouring exercises with the same `supersetID`.
enum WorkoutSupersets {
    struct Position: Equatable {
        /// 0 for the first superset in the workout, 1 for the next.
        let group: Int
        let index: Int
        let count: Int
    }

    private static func runs(_ exercises: [WorkoutExercise]) -> [[WorkoutExercise]] {
        exercises.reduce(into: []) { runs, exercise in
            if let id = exercise.supersetID, runs.last?.last?.supersetID == id {
                runs[runs.count - 1].append(exercise)
            } else {
                runs.append([exercise])
            }
        }
    }

    /// Where each grouped exercise sits. Exercises on their own are left out.
    static func positions(_ exercises: [WorkoutExercise]) -> [UUID: Position] {
        var result: [UUID: Position] = [:]
        for (group, run) in runs(exercises).filter({ $0.count > 1 }).enumerated() {
            for (index, exercise) in run.enumerated() {
                result[exercise.id] = Position(group: group, index: index, count: run.count)
            }
        }
        return result
    }

    /// Joins an exercise, and any superset it is in, with the exercise or superset below.
    static func joinWithNext(_ exercise: WorkoutExercise, in exercises: [WorkoutExercise]) {
        let runs = runs(exercises)
        guard let index = runs.firstIndex(where: { $0.contains { $0 === exercise } }), index + 1 < runs.count else { return }
        let id = UUID()
        for member in runs[index] + runs[index + 1] { member.supersetID = id }
    }

    /// Removes groups that moving or removing an exercise has left with one member or split in two.
    static func repair(_ exercises: [WorkoutExercise]) {
        var used: Set<UUID> = []
        for run in runs(exercises) {
            guard let id = run[0].supersetID else { continue }
            if run.count == 1 {
                run[0].supersetID = nil
            } else if !used.insert(id).inserted {
                let new = UUID()
                for member in run { member.supersetID = new }
            }
        }
    }
}
