import Foundation

/// How many sets trained a muscle.
public struct MuscleSets: Identifiable, Hashable, Sendable {
    public let muscle: Muscle
    public let sets: Int
    public var id: Muscle { muscle }

    /// Sets for each muscle, most first. A set counts once for every primary muscle of its exercise.
    /// Muscles without sets are left out.
    public static func count(
        in workouts: some Sequence<LoggedWorkout>, primaryMuscles: [String: [Muscle]]
    ) -> [MuscleSets] {
        var counts: [Muscle: Int] = [:]
        for exercise in workouts.lazy.flatMap(\.exercises) {
            for muscle in Set(primaryMuscles[exercise.exerciseID] ?? []) {
                counts[muscle, default: 0] += exercise.sets.count
            }
        }
        return counts.filter { $0.value > 0 }
            .map { MuscleSets(muscle: $0.key, sets: $0.value) }
            .sorted { ($1.sets, $0.muscle.rawValue) < ($0.sets, $1.muscle.rawValue) }
    }
}
