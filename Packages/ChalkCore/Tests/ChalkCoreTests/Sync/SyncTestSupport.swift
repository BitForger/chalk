import Foundation
import SwiftData
@testable import ChalkCore

/// Changes the store the way an import from iCloud does: with another context of the same container.
@MainActor
func elsewhere(_ container: ModelContainer, _ change: (ModelContext) throws -> Void) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    try change(context)
    try context.save()
}

extension ModelContext {
    func all<Model: PersistentModel>(_ type: Model.Type = Model.self) throws -> [Model] {
        try fetch(FetchDescriptor<Model>())
    }
}

/// The defaults of one device, removed again afterwards.
final class DeviceDefaults {
    let name = "chalk.tests.\(UUID())"
    var defaults: UserDefaults { UserDefaults(suiteName: name)! }
    deinit { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
}

/// What observers of the session were told.
@MainActor
final class Told: WorkoutObserver {
    private(set) var events: [String] = []
    func workoutDidStart(_ workout: Workout) { events.append("start \(workout.title)") }
    func workoutDidChange(_ workout: Workout) { events.append("change \(workout.title)") }
    func workoutDidFinish(_ workout: Workout) { events.append("finish \(workout.title)") }
    func workoutDidDiscard(id: UUID) { events.append("discard \(id)") }
    func finishedWorkoutDidChange(_ workout: Workout) { events.append("changed finished \(workout.title)") }
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) { events.append("deleted \(id)") }
}

/// A workout with one exercise of two sets, the first ticked off a minute after the start.
@discardableResult
func insertWorkout(
    _ title: String, startedAt: Date, endedAt: Date? = nil, id: UUID = UUID(), ticked: Int = 1,
    into context: ModelContext
) -> Workout {
    let workout = Workout(title: title, startedAt: startedAt, endedAt: endedAt)
    workout.id = id
    context.insert(workout)
    let exercise = WorkoutExercise(exerciseID: "Barbell_Squat", exerciseName: "Squat")
    workout.append(exercise)
    for index in 0..<2 {
        exercise.append(WorkoutSet(
            sortIndex: index, weightKilograms: 100, reps: 5,
            completedAt: index < ticked ? startedAt.addingTimeInterval(60 * Double(index + 1)) : nil))
    }
    return workout
}
