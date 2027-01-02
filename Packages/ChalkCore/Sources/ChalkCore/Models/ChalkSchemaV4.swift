import Foundation
import SwiftData

/// Adds the goals of routines, and the numbers typed for their sets. The earlier models are used unchanged, and
/// the new ones refer to them by ID, never by relationship, so nothing already stored has to move.
///
/// The rules at the top of `ChalkSchemaV1.swift` apply here too.
public enum ChalkSchemaV4: VersionedSchema {
    public static let versionIdentifier = Schema.Version(4, 0, 0)

    public static var models: [any PersistentModel.Type] {
        ChalkSchemaV3.models + [RoutineGoal.self, RoutineSetStart.self]
    }
}

public typealias RoutineGoal = ChalkSchemaV4.RoutineGoal
public typealias RoutineSetStart = ChalkSchemaV4.RoutineSetStart

extension ChalkSchemaV4 {
    /// What the user trains for with a routine. Only stored once it is chosen; until then a routine of a plan
    /// follows the plan. If sync produces two for a routine, the newest wins.
    @Model
    public final class RoutineGoal {
        public var routineID: UUID = UUID()
        /// A `PlanGoal`. Use `goal`.
        public var goalRaw: String = ""
        public var chosenAt: Date = Date.now

        public init(routineID: UUID, goal: PlanGoal, chosenAt: Date = .now) {
            self.routineID = routineID
            self.goalRaw = goal.rawValue
            self.chosenAt = chosenAt
        }
    }

    /// The reps and weight the user gave a set of a routine. The next workout starts with them, and from then on
    /// history says what comes next. If sync produces two for a set, the newest wins.
    @Model
    public final class RoutineSetStart {
        public var setID: UUID = UUID()
        /// `nil` leaves it to progression.
        public var reps: Int?
        /// `nil` leaves it to progression.
        public var weightKilograms: Double?
        public var chosenAt: Date = Date.now

        public init(setID: UUID, reps: Int? = nil, weightKilograms: Double? = nil, chosenAt: Date = .now) {
            self.setID = setID
            self.reps = reps
            self.weightKilograms = weightKilograms
            self.chosenAt = chosenAt
        }
    }
}

extension ChalkSchemaV4.RoutineGoal {
    /// `nil` when it was written by a version that knows more goals.
    public var goal: PlanGoal? { PlanGoal(rawValue: goalRaw) }
}

extension ModelContext {
    /// Oldest first, so that the last one for a routine is the one that counts.
    func goals(of routineIDs: [UUID]) throws -> [RoutineGoal] {
        guard !routineIDs.isEmpty else { return [] }
        return try fetch(FetchDescriptor<RoutineGoal>(
            predicate: #Predicate { routineIDs.contains($0.routineID) }, sortBy: [SortDescriptor(\.chosenAt)]))
    }

    /// Oldest first, so that the last one for a set is the one that counts.
    func starts(ofSets setIDs: [UUID]) throws -> [RoutineSetStart] {
        guard !setIDs.isEmpty else { return [] }
        return try fetch(FetchDescriptor<RoutineSetStart>(
            predicate: #Predicate { setIDs.contains($0.setID) }, sortBy: [SortDescriptor(\.chosenAt)]))
    }

    /// The numbers the next workout from a routine starts with, by the ID of the set. Once its exercise has been
    /// done in a workout from the routine, a set's numbers are used up.
    @MainActor
    func pendingStarts(of routine: Routine) throws -> [UUID: RoutineSetStart] {
        var pending: [UUID: RoutineSetStart] = [:]
        let routineID: UUID? = routine.id
        for exercise in routine.orderedExercises {
            let starts = try starts(ofSets: exercise.orderedSets.map(\.id))
            guard !starts.isEmpty else { continue }
            let done = try WorkoutHistory(context: self).entries(for: exercise.exerciseID).first {
                $0.workout?.routineID == routineID && $0.orderedSets.contains(where: \.isCompleted)
            }?.workout?.startedAt ?? .distantPast
            for start in starts where start.chosenAt > done { pending[start.setID] = start }
        }
        return pending
    }
}
