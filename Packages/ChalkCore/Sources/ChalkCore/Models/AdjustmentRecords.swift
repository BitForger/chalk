import Foundation
import SwiftData

extension ChalkSchemaV3 {
    /// How one workout was made lighter or shorter. If sync produces two for a workout, the newest wins.
    ///
    /// Never add why. A lighter day can be suggested from the menstrual cycle, which may not be stored anywhere.
    @Model
    public final class WorkoutAdjustment {
        public var workoutID: UUID = UUID()
        public var isLighter: Bool = false
        /// The time limit chosen, if any.
        public var minutes: Int?
        /// Whether the time limit took sets out. Kept, because `removedData` is not, and a short day must not
        /// count as sets left unfinished.
        public var wasShortened: Bool = false
        /// JSON of what was taken out, to put it back. `nil` once the workout is finished.
        public var removedData: Data?
        public var createdAt: Date = Date.now

        public init(workoutID: UUID, isLighter: Bool = false, minutes: Int? = nil, createdAt: Date = .now) {
            self.workoutID = workoutID
            self.isLighter = isLighter
            self.minutes = minutes
            self.createdAt = createdAt
        }
    }

    /// The user's decision to carry on with, change or refresh a plan. The newest one counts.
    @Model
    public final class PlanReview {
        public var planID: UUID = UUID()
        public var reviewedAt: Date = Date.now
        /// When the plan's workouts were last written anew. Earlier workouts were done to other set counts.
        public var planChangedAt: Date?

        public init(planID: UUID, reviewedAt: Date = .now) {
            self.planID = planID
            self.reviewedAt = reviewedAt
        }
    }
}

extension ModelContext {
    /// Oldest first, so that the last one for a workout is the one that counts.
    func adjustments(for workoutIDs: [UUID]) throws -> [WorkoutAdjustment] {
        guard !workoutIDs.isEmpty else { return [] }
        return try fetch(FetchDescriptor<WorkoutAdjustment>(
            predicate: #Predicate { workoutIDs.contains($0.workoutID) },
            sortBy: [SortDescriptor(\.createdAt)]
        ))
    }

    /// Oldest first.
    func reviews(of planID: UUID) throws -> [PlanReview] {
        try fetch(FetchDescriptor<PlanReview>(
            predicate: #Predicate { $0.planID == planID },
            sortBy: [SortDescriptor(\.reviewedAt)]
        ))
    }
}
