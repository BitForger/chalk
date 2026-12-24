import Foundation

extension WorkoutSnapshot {
    public func location(of setID: UUID) -> (exercise: Exercise, index: Int)? {
        for exercise in exercises {
            if let index = exercise.sets.firstIndex(where: { $0.id == setID }) { return (exercise, index) }
        }
        return nil
    }

    public func set(_ id: UUID) -> Set? {
        location(of: id).map { $0.exercise.sets[$0.index] }
    }

    public var completedSetCount: Int {
        exercises.reduce(0) { $0 + $1.sets.count(where: \.isCompleted) }
    }

    /// The next unfinished set after `setID`: the other exercises of its superset first, then the rest of
    /// its exercise, then later exercises, then anything that was skipped.
    public func nextSet(after setID: UUID?) -> UUID? {
        guard let setID, let current = exercises.firstIndex(where: { $0.sets.contains { $0.id == setID } }) else {
            return exercises.lazy.compactMap(Self.firstOpenSet).first
        }
        let group = supersetRange(around: current)
        let partners = Array(group.suffix(from: current + 1)) + Array(group.prefix(upTo: current))
        let later = Array(exercises.indices.suffix(from: group.upperBound))
        let earlier = Array(exercises.indices.prefix(upTo: group.lowerBound))
        return (partners + [current] + later + earlier).lazy.compactMap { index in
            let exercise = exercises[index]
            guard index == current, let position = exercise.sets.firstIndex(where: { $0.id == setID }) else {
                return Self.firstOpenSet(exercise)
            }
            return exercise.sets[(position + 1)...].first { !$0.isCompleted }?.id
                ?? exercise.sets[..<position].first { !$0.isCompleted }?.id
        }.first
    }

    private static func firstOpenSet(_ exercise: Exercise) -> UUID? {
        exercise.sets.first { !$0.isCompleted }?.id
    }

    private func supersetRange(around index: Int) -> Range<Int> {
        guard let superset = exercises[index].supersetID else { return index..<index + 1 }
        var range = index..<index + 1
        while range.lowerBound > 0, exercises[range.lowerBound - 1].supersetID == superset {
            range = range.lowerBound - 1..<range.upperBound
        }
        while range.upperBound < exercises.count, exercises[range.upperBound].supersetID == superset {
            range = range.lowerBound..<range.upperBound + 1
        }
        return range
    }
}
