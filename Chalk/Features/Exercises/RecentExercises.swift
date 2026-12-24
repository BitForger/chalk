import ChalkCore

extension WorkoutHistory {
    /// IDs of the exercises in the latest finished workouts, most recent first and without repeats.
    func recentExerciseIDs(limit: Int = 8) throws -> [String] {
        var ids: [String] = []
        for workout in try finished(limit: 12) {
            for exercise in workout.orderedExercises where !ids.contains(exercise.exerciseID) {
                ids.append(exercise.exerciseID)
                if ids.count == limit { return ids }
            }
        }
        return ids
    }
}
