import Foundation

/// One month of the history list.
nonisolated struct HistoryMonth: Identifiable, Equatable {
    let start: Date
    var workouts: [WorkoutSummary]
    var id: Date { start }

    /// Groups workouts that are already sorted newest first, keeping only those that match every word of `query`.
    static func group(_ workouts: [WorkoutSummary], query: String, calendar: Calendar = .current) -> [HistoryMonth] {
        let words = query.split(whereSeparator: \.isWhitespace)
        var months: [HistoryMonth] = []
        var current: DateInterval?
        for workout in workouts where workout.matches(words) {
            // `DateInterval.contains` includes the end, which belongs to the next month.
            if let current, current.start <= workout.startedAt, workout.startedAt < current.end {
                months[months.count - 1].workouts.append(workout)
            } else {
                let month = calendar.dateInterval(of: .month, for: workout.startedAt)
                current = month
                months.append(HistoryMonth(start: month?.start ?? workout.startedAt, workouts: [workout]))
            }
        }
        return months
    }
}
