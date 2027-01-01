#if DEBUG
import ChalkCore
import Foundation
import SwiftData

/// Sync without iCloud, for `-sync-sample`: a moment after launch a workout arrives, as from another device.
enum SyncSample {
    static func notices(changing container: ModelContainer) -> AsyncStream<SyncNotice> {
        let (notices, continuation) = AsyncStream.makeStream(of: SyncNotice.self)
        Task {
            var event = SyncEvent(id: UUID(), kind: .download, stage: .started)
            continuation.yield(.event(event))
            try? await Task.sleep(for: .seconds(2))
            do { try addWorkout(to: container) } catch { assertionFailure("\(error)") }
            event.stage = .succeeded(.now)
            continuation.yield(.event(event))
        }
        return notices
    }

    /// With another context, as a real download does.
    private static func addWorkout(to container: ModelContainer) throws {
        let context = ModelContext(container)
        let start = Date.now.addingTimeInterval(-3600)
        let workout = Workout(title: "From Another Device", startedAt: start, endedAt: start.addingTimeInterval(1800))
        context.insert(workout)
        let exercise = WorkoutExercise(exerciseID: "Barbell_Squat", exerciseName: "Barbell Squat")
        workout.append(exercise)
        exercise.append(WorkoutSet(weightKilograms: 100, reps: 5, completedAt: start.addingTimeInterval(60)))
        try context.save()
    }
}
#endif
