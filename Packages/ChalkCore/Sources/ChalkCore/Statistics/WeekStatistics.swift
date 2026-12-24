import Foundation

/// Totals for one calendar week.
public struct WeekStatistics: Identifiable, Hashable, Sendable {
    /// The first moment of the week. Not always midnight: some time zones skip it when the clocks change.
    public let start: Date
    public internal(set) var workouts = 0
    public internal(set) var sets = 0
    public internal(set) var volumeKilograms = 0.0
    public internal(set) var trainingSeconds = 0.0

    public var id: Date { start }

    init(start: Date) {
        self.start = start
    }

    /// One entry for each week from the one containing `first` to the one containing `last`, including empty weeks.
    public static func weeks(
        from first: Date, through last: Date, workouts: [LoggedWorkout], calendar: Calendar
    ) -> [WeekStatistics] {
        var weeks: [WeekStatistics] = []
        var indexes: [Date: Int] = [:]
        var next = calendar.dateInterval(of: .weekOfYear, for: first)
        while let week = next, week.start <= last {
            indexes[week.start] = weeks.count
            weeks.append(WeekStatistics(start: week.start))
            next = calendar.dateInterval(of: .weekOfYear, for: week.end)
        }
        for workout in workouts {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: workout.startedAt)?.start,
                  let index = indexes[start] else { continue }
            weeks[index].workouts += 1
            weeks[index].sets += workout.setCount
            weeks[index].volumeKilograms += workout.volumeKilograms
            weeks[index].trainingSeconds += workout.duration
        }
        return weeks
    }

    /// The most recent `count` weeks, ending with the one containing `now`.
    public static func recent(
        _ count: Int, workouts: [LoggedWorkout], now: Date, calendar: Calendar
    ) -> [WeekStatistics] {
        guard let first = calendar.date(byAdding: .weekOfYear, value: 1 - count, to: now) else { return [] }
        return weeks(from: first, through: now, workouts: workouts, calendar: calendar)
    }
}
