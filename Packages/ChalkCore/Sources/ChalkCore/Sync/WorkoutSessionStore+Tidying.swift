import Foundation
import SwiftData

extension WorkoutSessionStore {
    /// How long another device's workout is left alone after it was last touched.
    private static let abandonedAfter: TimeInterval = 24 * 60 * 60

    /// Puts the store in order after an import from iCloud, in one save, without telling the observers:
    ///
    /// - Of several workouts, routines, plans or custom exercises with one ID, those with a later date than another
    ///   are deleted with their children. Answers, adjustments and reviews belong to every copy and stay.
    /// - Another device's workout in progress that was last touched over a day ago, and has a set ticked off, is
    ///   ended at its last one. Nothing is removed from it.
    ///
    /// Afterwards, changed or not, call `reload()` here and on `ExerciseLibrary`.
    /// - Returns: Whether anything changed. With `SaveError` it did, and is kept in memory.
    @discardableResult
    public func tidy(now: Date = .now) throws -> Bool {
        var descriptor = FetchDescriptor<Workout>()
        // No sets are read to find duplicates, however long the history.
        descriptor.propertiesToFetch = [\.id, \.startedAt, \.endedAt]
        let workouts = try context.fetch(descriptor)
        let unfinished = workouts.filter(\.isActive)
        let unfinishedIDs = Set(unfinished.map(\.id))
        let finished = workouts.filter { !$0.isActive }

        // While any copy of a workout is unfinished, none is deleted: it might be kept instead of a finished one.
        // Only copies starting in the same second count, so that a start time edited on one device can't make the
        // others keep a different one than this device does.
        struct Copy: Hashable {
            var id: UUID
            var second: Double
        }
        let surplusWorkouts = Self.surplus(
            of: finished.filter { !unfinishedIDs.contains($0.id) },
            key: { Copy(id: $0.id, second: $0.startedAt.timeIntervalSinceReferenceDate.rounded(.down)) },
            date: \.startedAt)
        let surplusRoutines = Self.surplus(
            of: try context.fetch(FetchDescriptor<Routine>()), key: \.id, date: \.createdAt)
        let surplusPlans = Self.surplus(
            of: try context.fetch(FetchDescriptor<TrainingPlan>()), key: \.id, date: \.createdAt)
        let surplusExercises = Self.surplus(
            of: try context.fetch(FetchDescriptor<CustomExercise>()), key: \.exerciseID, date: \.createdAt)

        // An unfinished copy of this device's workout, or of a finished one, is left over and stays as it is.
        let ownIDs = Set([activeID, rememberedID].compactMap(\.self))
        let finishedIDs = Set(finished.map(\.id))
        let abandoned = try abandoned(
            unfinished.filter { !ownIDs.contains($0.id) && !finishedIDs.contains($0.id) }, now: now)
        let adjustments = try context.adjustments(for: abandoned.map(\.workout.id))

        guard !surplusWorkouts.isEmpty || !surplusRoutines.isEmpty || !surplusPlans.isEmpty
            || !surplusExercises.isEmpty || !abandoned.isEmpty else { return false }
        try commit {
            for (workout, end) in abandoned { workout.endedAt = end }
            // Nothing can be put back into a finished workout.
            for adjustment in adjustments { adjustment.removedData = nil }
            surplusWorkouts.forEach(context.delete)
            surplusRoutines.forEach(context.delete)
            surplusPlans.forEach(context.delete)
            surplusExercises.forEach(context.delete)
        }
        return true
    }

    /// The items that share their `key` with one of an earlier date. So no item can vanish, whatever part of the
    /// others a device has received: each deletes only what has an earlier copy, and the earliest of all has none.
    private static func surplus<Item>(of items: [Item], key: (Item) -> some Hashable, date: (Item) -> Date) -> [Item] {
        Dictionary(grouping: items, by: key).values.flatMap { copies -> [Item] in
            guard copies.count > 1, let earliest = copies.map({ date($0).syncMilliseconds }).min() else { return [] }
            return copies.filter { date($0).syncMilliseconds > earliest }
        }
    }

    /// Those to end, each with the time of its last set.
    private func abandoned(_ candidates: [Workout], now: Date) throws -> [(workout: Workout, end: Date)] {
        guard !candidates.isEmpty else { return [] }
        // A context of its own, because sets that arrived for a workout already loaded here can be missing from it.
        let reader = ModelContext(context.container)
        return try candidates.compactMap { candidate in
            let id = candidate.persistentModelID
            let stored = try reader.fetch(
                FetchDescriptor<Workout>(predicate: #Predicate { $0.persistentModelID == id })).first
            guard let stored else { return nil }
            // Loaded before they are read, because the next download may delete meanwhile (see `WasDeleted.swift`).
            let entries = try reader.fetch(FetchDescriptor<WorkoutExercise>(
                predicate: #Predicate { $0.workout?.persistentModelID == id }))
            let sets = try entries.map(\.persistentModelID).flatMap { entry in
                try reader.fetch(FetchDescriptor<WorkoutSet>(
                    predicate: #Predicate { $0.exercise?.persistentModelID == entry }))
            }
            return try withExtendedLifetime(sets) {
                guard !stored.completedSets.isEmpty,
                      now.timeIntervalSince(stored.lastActivity) > Self.abandonedAfter,
                      try context.refetch(candidate), candidate.isActive else { return nil }
                return (candidate, stored.lastActivity)
            }
        }
    }
}
