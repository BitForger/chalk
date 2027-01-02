import Foundation
import SwiftData

/// The reps and weight the user gave a set of a routine. The next workout starts with them, and from then on history
/// says what comes next.
public struct SetStart: Hashable, Sendable {
    /// `nil` leaves it to progression.
    public var reps: Int?
    /// `nil` leaves it to progression.
    public var weightKilograms: Double?
    public var chosenAt: Date

    public init(reps: Int? = nil, weightKilograms: Double? = nil, chosenAt: Date = .now) {
        self.reps = reps
        self.weightKilograms = weightKilograms
        self.chosenAt = chosenAt
    }
}

extension ModelContext {
    /// The numbers the next workout from a routine starts with, by the ID of the set. Once its exercise has been
    /// done in a workout from the routine, a set's numbers are used up.
    @MainActor
    func pendingStarts(of routine: Routine) throws -> [UUID: SetStart] {
        var pending: [UUID: SetStart] = [:]
        let routineID: UUID? = routine.id
        for exercise in routine.orderedExercises {
            let starts = exercise.orderedSets.compactMap { set in set.start.map { (setID: set.id, start: $0) } }
            guard !starts.isEmpty else { continue }
            let done = try WorkoutHistory(context: self).entries(for: exercise.exerciseID).first {
                $0.workout?.routineID == routineID && $0.orderedSets.contains(where: \.isCompleted)
            }?.workout?.startedAt ?? .distantPast
            for (setID, start) in starts where start.chosenAt > done { pending[setID] = start }
        }
        return pending
    }
}
