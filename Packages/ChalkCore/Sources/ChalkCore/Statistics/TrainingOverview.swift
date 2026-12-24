import Foundation

/// Everything the Home tab shows, calculated in one go.
public struct TrainingOverview: Sendable {
    public static let recentWeekCount = 12
    public static let muscleDayCount = 28

    public let now: Date
    public let calendar: Calendar
    /// The last 12 weeks, ending with this one.
    public let weeks: [WeekStatistics]
    public let streak: WeeklyStreak
    /// Workouts by the start of the day they began on, oldest first.
    public let days: [Date: [LoggedWorkout]]
    public let firstWorkoutDate: Date?
    /// Sets for each muscle over the last 28 days.
    public let muscles: [MuscleSets]
    public let exercises: [String: ExerciseHistory]

    public init(workouts: [LoggedWorkout], primaryMuscles: [String: [Muscle]], now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
        weeks = WeekStatistics.recent(Self.recentWeekCount, workouts: workouts, now: now, calendar: calendar)
        streak = WeeklyStreak(dates: workouts.lazy.map(\.startedAt), now: now, calendar: calendar)
        days = Dictionary(grouping: workouts.sorted { $0.startedAt < $1.startedAt }) {
            calendar.startOfDay(for: $0.startedAt)
        }
        firstWorkoutDate = workouts.lazy.map(\.startedAt).min()
        let today = calendar.startOfDay(for: now)
        let muscleStart = calendar.date(byAdding: .day, value: 1 - Self.muscleDayCount, to: today) ?? today
        muscles = MuscleSets.count(
            in: workouts.lazy.filter { $0.startedAt >= muscleStart && $0.startedAt <= now },
            primaryMuscles: primaryMuscles)
        exercises = ExerciseHistory.all(in: workouts)
    }

    public var isEmpty: Bool { days.isEmpty }
    public var thisWeek: WeekStatistics? { weeks.last }
    public var lastWeek: WeekStatistics? { weeks.dropLast().last }

    /// Oldest first. IDs of deleted workouts are skipped.
    public func workouts(withIDs ids: [UUID]) -> [LoggedWorkout] {
        days.values.joined().filter { ids.contains($0.id) }.sorted { $0.startedAt < $1.startedAt }
    }

    /// Exercises done most often, for suggesting what to pin.
    public func mostTrained(_ count: Int, excluding excluded: [String]) -> [ExerciseHistory] {
        Array(exercises.values.filter { !excluded.contains($0.exerciseID) }
            .sorted { ($1.sessions.count, $0.exerciseID) < ($0.sessions.count, $1.exerciseID) }
            .prefix(count))
    }
}

extension StatisticsReader {
    @concurrent
    public func overview(
        primaryMuscles: [String: [Muscle]], now: Date, calendar: Calendar
    ) async throws -> TrainingOverview {
        try await TrainingOverview(
            workouts: workouts(), primaryMuscles: primaryMuscles, now: now, calendar: calendar)
    }
}
