import ChalkCore
import Foundation

/// Finds the records broken during a workout.
enum WorkoutRecordBook {
    /// Replays the completed sets in the order they were done, so each one also has to beat the sets before it.
    /// - Parameter earlier: records from finished workouts, by exercise ID.
    static func broken(in workout: Workout, earlier: [String: ExerciseRecords]) -> [UUID: [RecordKind]] {
        var records = earlier
        var result: [UUID: [RecordKind]] = [:]
        let sets = workout.orderedExercises.flatMap { exercise in
            exercise.orderedSets.filter(\.isCompleted).map { (id: exercise.exerciseID, set: $0) }
        }
        let inOrder = sets.enumerated().sorted {
            let (left, right) = ($0.element.set.completedAt ?? .distantPast, $1.element.set.completedAt ?? .distantPast)
            return left == right ? $0.offset < $1.offset : left < right
        }
        for (_, entry) in inOrder {
            var book = records[entry.id] ?? ExerciseRecords()
            let kinds = book.broken(by: entry.set)
            if !kinds.isEmpty { result[entry.set.id] = kinds }
            book.include(entry.set)
            records[entry.id] = book
        }
        return result
    }

    static func name(of kind: RecordKind) -> String {
        switch kind {
        case .heaviestWeight: String(localized: "Heaviest Weight")
        case .estimatedOneRepMax: String(localized: "Estimated 1RM")
        case .setVolume: String(localized: "Set Volume")
        case .mostReps: String(localized: "Most Reps")
        case .longestDuration: String(localized: "Longest Time")
        case .longestDistance: String(localized: "Longest Distance")
        }
    }

    static func names(of kinds: [RecordKind]) -> String {
        kinds.map(name).formatted(.list(type: .and))
    }
}
