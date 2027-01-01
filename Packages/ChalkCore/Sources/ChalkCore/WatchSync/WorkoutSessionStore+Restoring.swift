import Foundation
import SwiftData

extension WorkoutSessionStore {
    /// Puts back a set that making the workout lighter or shorter took out, because the watch logged it
    /// before it heard about that. A whole exercise comes back if it was taken out with the set.
    /// Does nothing when no adjustment took the set out, for example because the user deleted it.
    public func restoreRemovedSet(_ setID: UUID, in workout: Workout) throws {
        try require(workout)
        guard let record = try context.adjustments(for: [workout.id]).last, let data = record.removedData else {
            return
        }
        var removed = try RemovedWork(data: data)
        var back = RemovedWork()
        if let index = removed.sets.firstIndex(where: { $0.record.id == setID }) {
            back.sets = [removed.sets.remove(at: index)]
        } else if let index = removed.exercises.firstIndex(where: { $0.record.sets.contains { $0.id == setID } }) {
            back.exercises = [removed.exercises.remove(at: index)]
        } else {
            return
        }
        let restored = back.restored(to: workout.orderedExercises.map(ChalkBackup.WorkoutExerciseRecord.init))
        // The exercise of the set may be gone since.
        guard restored.contains(where: { $0.sets.contains { $0.id == setID } }) else { return }
        let remaining = try removed.encoded()
        planChanges += 1
        try commit {
            apply(restored, without: SessionAdjuster.Cut(), to: workout)
            record.removedData = remaining
        } then: {
            notifyChange(of: workout)
        }
    }
}
