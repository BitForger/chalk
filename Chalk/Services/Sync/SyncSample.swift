#if DEBUG
import ChalkCore
import Foundation
import SwiftData
import UIKit

/// Sync without iCloud, for `-sync-sample`. Changes arrive through a context of its own, as from another device:
/// - alone: a moment after launch a workout arrives. `on-disk` does the same to a store in a temporary folder, which
///   the switch opens anew.
/// - `outdated`: the same, and another device has a newer version of the store.
/// - `delete`: when the app comes back from the background, the routines are gone and the workouts renamed.
/// - `stress`: again and again, something is deleted, changed or added, and now and then everything goes at once, as
///   when the user signs out of iCloud. `stress-on-disk` does the same to a store in a temporary folder.
enum SyncSample {
    static var mode: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-sync-sample") else { return nil }
        return index + 1 < arguments.count && !arguments[index + 1].hasPrefix("-") ? arguments[index + 1] : ""
    }

    static var isOnDisk: Bool { mode?.hasSuffix("on-disk") == true }

    static func onDiskContainer() throws -> ModelContainer {
        try ChalkStore.container(at: .temporaryDirectory.appending(path: "Sync Sample \(UUID()).store"))
    }

    static func notices(changing container: ModelContainer) -> AsyncStream<SyncNotice> {
        let (notices, continuation) = AsyncStream.makeStream(of: SyncNotice.self)
        func download(_ change: () async throws -> Void) async {
            var event = SyncEvent(id: UUID(), kind: .download, stage: .started)
            continuation.yield(.event(event))
            do { try await change() } catch { assertionFailure("\(error)") }
            event.stage = .succeeded(.now)
            continuation.yield(.event(event))
        }
        Task {
            switch mode {
            case "delete":
                let returns = NotificationCenter.default.notifications(
                    named: UIApplication.willEnterForegroundNotification)
                for await _ in returns.map({ _ in () }) {
                    await download { try await SyncStress.deleteRoutines(in: container) }
                }
            case "stress", "stress-on-disk":
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 100...700)))
                    if Int.random(in: 0..<80) == 0 {
                        let batched = mode == "stress-on-disk" && Bool.random()
                        await download { try await SyncStress.deleteEverything(in: container, batched: batched) }
                        try? await Task.sleep(for: .seconds(4))
                        await download { try SyncStress.fill(container) }
                    } else {
                        await download { try await SyncStress.change(container) }
                    }
                }
            default:
                try? await Task.sleep(for: .seconds(2))
                await download { try addWorkout(to: container) }
            }
        }
        return notices
    }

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
