import Foundation
import SwiftData

extension Date {
    /// iCloud keeps dates to the millisecond. Compared more finely, two devices could each see one pair of copies
    /// in the opposite order, and both copies would be deleted.
    var syncMilliseconds: Int64 {
        // The hundredth makes up for a date that comes back a hair short of its millisecond.
        Int64((timeIntervalSinceReferenceDate * 1000 + 0.01).rounded(.down))
    }
}

extension ChalkStore {
    /// Makes a store ready to sync for the first time, or for the first time with a new version of the store: keeps a
    /// safety copy of what it holds, then stamps its dates. Sync may start over after a new version, and delete what it
    /// did not upload yet.
    /// - Parameters:
    ///   - stampsDates: Only the first time. Later it would change what other devices have.
    ///   - plateSettings: They are not in the store, and go into the copy.
    public static func prepareForSync(
        _ container: ModelContainer, stampsDates: Bool = true, safetyCopies: SafetyCopies = SafetyCopies(),
        plateSettings: ChalkBackup.PlateRecord? = nil
    ) throws {
        var backup = try ChalkBackup(context: ModelContext(container), createdAt: .now)
        backup.plateSettings = plateSettings
        if !backup.isEmpty { try safetyCopies.save(backup) }
        if stampsDates { try stampDates(in: container) }
    }

    /// Gives every date that tells copies of one item apart a random millisecond within its second, and saves once.
    /// Two devices filled from one backup hold the same items with the same dates. Call this before the store first
    /// syncs, so that `WorkoutSessionStore.tidy` can later keep one of each. Nothing else may be using the store's
    /// contexts with unsaved changes, and stores made before this must reload.
    public static func stampDates(in container: ModelContainer) throws {
        var generator = SystemRandomNumberGenerator()
        try stampDates(in: container, using: &generator)
    }

    public static func stampDates(
        in container: ModelContainer, using generator: inout some RandomNumberGenerator
    ) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false

        // Each table once, which is far quicker than following the relationships of every workout.
        let exercises = try context.fetch(FetchDescriptor<WorkoutExercise>())
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.completedAt != nil }))
        var firstCompleted: [PersistentIdentifier: Date] = [:]
        withExtendedLifetime(exercises) {
            for set in sets {
                guard let date = set.completedAt, let workout = set.exercise?.workout else { continue }
                let id = workout.persistentModelID
                firstCompleted[id] = min(firstCompleted[id] ?? date, date)
            }
        }

        for workout in try context.fetch(FetchDescriptor<Workout>()) {
            // A start never passes the end or the first set ticked off.
            let limit = [workout.endedAt, firstCompleted[workout.persistentModelID]].compactMap(\.self).min()
            workout.startedAt = stamped(workout.startedAt, notAfter: limit, using: &generator)
        }
        for routine in try context.fetch(FetchDescriptor<Routine>()) {
            routine.createdAt = stamped(routine.createdAt, using: &generator)
        }
        for plan in try context.fetch(FetchDescriptor<TrainingPlan>()) {
            plan.createdAt = stamped(plan.createdAt, using: &generator)
        }
        for exercise in try context.fetch(FetchDescriptor<CustomExercise>()) {
            exercise.createdAt = stamped(exercise.createdAt, using: &generator)
        }
        try context.save()
    }

    /// A date in the same whole second, or `date` itself when the limit leaves no room.
    static func stamped(
        _ date: Date, notAfter limit: Date? = nil, using generator: inout some RandomNumberGenerator
    ) -> Date {
        let second = date.timeIntervalSinceReferenceDate.rounded(.down)
        let room = limit.map { max($0, date).timeIntervalSinceReferenceDate - second } ?? 1
        // A quarter of a millisecond in, so that cutting or rounding to milliseconds both give the one chosen.
        let last = Int(min(999, (room * 1000 - 0.25).rounded(.down)))
        guard last >= 0 else { return date }
        let millisecond = Int.random(in: 0...last, using: &generator)
        return Date(timeIntervalSinceReferenceDate: second + (Double(millisecond) + 0.25) / 1000)
    }
}
