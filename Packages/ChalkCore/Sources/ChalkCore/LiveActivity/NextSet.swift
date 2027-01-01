import Foundation

/// The set to do next, ready to show outside the app.
public struct NextSet: Codable, Hashable, Sendable {
    public var exerciseName: String
    public var number: Int
    public var count: Int
    /// Weight and reps, for example `60 kg × 5`. `nil` when nothing is filled in yet.
    public var detail: String?

    public init(exerciseName: String, number: Int, count: Int, detail: String? = nil) {
        self.exerciseName = exerciseName
        self.number = number
        self.count = count
        self.detail = detail
    }
}

extension ChalkSchemaV1.Workout {
    /// The first unfinished set, starting from the exercise done last.
    /// Supersets alternate: the member with the fewest finished sets comes next. `nil` when every set is done.
    public var nextUnfinishedSet: WorkoutSet? {
        nextExercise(in: orderedExercises)?.orderedSets.first { !$0.isCompleted }
    }

    /// `nextUnfinishedSet`, ready to show.
    /// - Parameter suggested: What the app shows where the set has no number of its own yet.
    public func nextSet(
        unit: WeightUnit, suggested: (WorkoutSet) -> (weightKilograms: Double?, reps: Int?) = { _ in (nil, nil) }
    ) -> NextSet? {
        guard let set = nextUnfinishedSet, let exercise = set.exercise else { return nil }
        let sets = exercise.orderedSets
        return NextSet(
            exerciseName: String(exercise.exerciseName.prefix(100)),
            number: (sets.firstIndex { $0 === set } ?? 0) + 1, count: sets.count,
            detail: set.summary(unit: unit, suggested: suggested(set)))
    }

    private func nextExercise(in exercises: [WorkoutExercise]) -> WorkoutExercise? {
        func isUnfinished(_ index: Int) -> Bool { exercises[index].orderedSets.contains { !$0.isCompleted } }
        func finishedCount(_ index: Int) -> Int { exercises[index].orderedSets.count(where: \.isCompleted) }

        let lastDone = exercises.indices
            .compactMap { index in exercises[index].orderedSets.compactMap(\.completedAt).max().map { (index, $0) } }
            .max { $0.1 < $1.1 }?.0
        guard let lastDone else { return exercises.indices.first(where: isUnfinished).map { exercises[$0] } }

        // Neighbours in the same superset, or just the exercise itself.
        var group = lastDone...lastDone
        if let superset = exercises[lastDone].supersetID {
            while group.lowerBound > 0, exercises[group.lowerBound - 1].supersetID == superset {
                group = (group.lowerBound - 1)...group.upperBound
            }
            while group.upperBound < exercises.count - 1, exercises[group.upperBound + 1].supersetID == superset {
                group = group.lowerBound...(group.upperBound + 1)
            }
        }
        // Ties go to the member after the one done last. `min` keeps the first of equals.
        let rotation = Array(group.filter { $0 > lastDone }) + Array(group.filter { $0 <= lastDone })
        if let index = rotation.filter(isUnfinished).min(by: { finishedCount($0) < finishedCount($1) }) {
            return exercises[index]
        }
        let others = Array(exercises.indices.filter { $0 > group.upperBound })
            + Array(exercises.indices.filter { $0 < group.lowerBound })
        return others.first(where: isUnfinished).map { exercises[$0] }
    }
}

extension ChalkSchemaV1.WorkoutSet {
    /// Whatever is filled in, joined: `60 kg × 5`, `20 kg × 5–8`, `1:30`.
    func summary(
        unit: WeightUnit, suggested: (weightKilograms: Double?, reps: Int?) = (nil, nil)
    ) -> String? {
        let weightKilograms = weightKilograms ?? suggested.weightKilograms
        let reps = reps ?? suggested.reps
        var parts: [String] = []
        if let weightKilograms { parts.append(unit.string(fromKilograms: weightKilograms)) }
        if let reps {
            parts.append(reps.formatted())
        } else if let lower = targetRepsLower ?? targetRepsUpper {
            let upper = targetRepsUpper ?? lower
            parts.append(lower == upper ? lower.formatted() : "\(lower.formatted())–\(upper.formatted())")
        }
        if parts.count == 1, weightKilograms == nil {
            let isSingle = (reps ?? targetRepsUpper ?? targetRepsLower) == 1
            parts = [isSingle
                ? String(localized: "1 rep", bundle: .module) : String(localized: "\(parts[0]) reps", bundle: .module)]
        }
        if let durationSeconds {
            parts.append(Duration.seconds(durationSeconds).formatted(
                .time(pattern: durationSeconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
        }
        if let distanceMeters {
            parts.append(Measurement(value: distanceMeters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " × ")
    }
}
