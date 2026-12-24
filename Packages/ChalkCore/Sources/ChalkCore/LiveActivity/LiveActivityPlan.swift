import Foundation

/// Decides what to do with the Live Activities the system already has, so there is never more than one,
/// none outlives its workout, and one the user swiped away does not come back.
public struct LiveActivityPlan: Equatable, Sendable {
    /// The system ends an activity this long after it started.
    public static let systemLimit: TimeInterval = 8 * 3_600

    public enum State: Sendable {
        /// Can be updated.
        case running
        /// Ended by the system, and perhaps still on the Lock Screen.
        case ended
        /// Removed from the screen.
        case dismissed
    }

    public struct Existing: Sendable {
        public var id: String
        public var workoutID: UUID
        public var state: State

        public init(id: String, workoutID: UUID, state: State) {
            self.id = id
            self.workoutID = workoutID
            self.state = state
        }
    }

    /// The activity the app started last. Remembered across launches.
    public struct Started: Codable, Equatable, Sendable {
        public var workoutID: UUID
        public var date: Date

        public init(workoutID: UUID, date: Date) {
            self.workoutID = workoutID
            self.date = date
        }
    }

    /// The one to keep and update.
    public var keep: String?
    public var end: [String]
    /// `true` when the workout has no usable activity and should get a new one.
    public var needsNew: Bool

    public init(activeWorkoutID: UUID?, existing: [Existing], lastStarted: Started?, now: Date = .now) {
        let own = existing.filter { $0.workoutID == activeWorkoutID }
        let keep = own.first { $0.state == .running }?.id
        self.keep = keep
        end = existing.map(\.id).filter { $0 != keep }

        // Started for this workout, too young for the system to have ended it, and gone: the user removed it.
        let wasSwipedAway = lastStarted.map {
            $0.workoutID == activeWorkoutID && now < $0.date.addingTimeInterval(Self.systemLimit)
        } ?? false
        needsNew = activeWorkoutID != nil && keep == nil && (!wasSwipedAway || own.contains { $0.state == .ended })
    }
}
