import Foundation
import SwiftData

/// Adds the goals of routines. The earlier models are used unchanged, and the new one refers to a routine
/// by ID, never by relationship, so nothing already stored has to move.
///
/// The rules at the top of `ChalkSchemaV1.swift` apply here too.
public enum ChalkSchemaV4: VersionedSchema {
    public static let versionIdentifier = Schema.Version(4, 0, 0)

    public static var models: [any PersistentModel.Type] {
        ChalkSchemaV3.models + [RoutineGoal.self]
    }
}

public typealias RoutineGoal = ChalkSchemaV4.RoutineGoal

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
}
