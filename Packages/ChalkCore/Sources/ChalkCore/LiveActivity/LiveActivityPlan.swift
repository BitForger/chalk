import Foundation

/// Decides what to do with the Live Activities the system already has, so there is never more than one
/// and none outlives its workout.
public struct LiveActivityPlan: Equatable, Sendable {
    public struct Existing: Sendable {
        public var id: String
        public var workoutID: UUID
        /// `false` once the system or the user has ended it. It can then no longer be updated.
        public var isRunning: Bool

        public init(id: String, workoutID: UUID, isRunning: Bool) {
            self.id = id
            self.workoutID = workoutID
            self.isRunning = isRunning
        }
    }

    /// The one to keep and update.
    public var keep: String?
    public var end: [String]
    /// `true` when the workout has no usable activity and needs a new one.
    public var needsNew: Bool

    public init(activeWorkoutID: UUID?, existing: [Existing]) {
        let keep = existing.first { $0.workoutID == activeWorkoutID && $0.isRunning }?.id
        self.keep = keep
        end = existing.map(\.id).filter { $0 != keep }
        needsNew = activeWorkoutID != nil && keep == nil
    }
}
