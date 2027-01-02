import Foundation

/// Everything the Live Activity shows. The app fills it; the widget extension only draws it.
public struct WorkoutActivityState: Codable, Hashable, Sendable {
    /// Empty for an unnamed workout.
    public var title: String
    public var startedAt: Date
    /// `nil` when every set is done or there are none yet.
    public var nextSet: NextSet?
    public var completedSets: Int
    public var totalSets: Int
    /// From when the rest started to when it ends. `nil` when not resting.
    public var rest: ClosedRange<Date>?

    public init(
        title: String, startedAt: Date, nextSet: NextSet? = nil,
        completedSets: Int = 0, totalSets: Int = 0, rest: ClosedRange<Date>? = nil
    ) {
        self.title = title
        self.startedAt = startedAt
        self.nextSet = nextSet
        self.completedSets = completedSets
        self.totalSets = totalSets
        self.rest = rest
    }

    public init(
        workout: Workout, unit: WeightUnit, rest: ClosedRange<Date>?,
        suggested: (WorkoutSet) -> (weightKilograms: Double?, reps: Int?) = { _ in (nil, nil) }
    ) {
        let sets = workout.orderedExercises.flatMap(\.orderedSets)
        // The system rejects states over 4 KB, so long names are cut.
        self.init(
            title: String(workout.title.prefix(100)), startedAt: workout.startedAt,
            nextSet: workout.nextSet(unit: unit, suggested: suggested),
            completedSets: sets.count(where: \.isCompleted), totalSets: sets.count, rest: rest)
    }
}

#if os(iOS)
import ActivityKit

public struct WorkoutActivityAttributes: ActivityAttributes {
    public typealias ContentState = WorkoutActivityState
    public let workoutID: UUID

    public init(workoutID: UUID) { self.workoutID = workoutID }
}
#endif
