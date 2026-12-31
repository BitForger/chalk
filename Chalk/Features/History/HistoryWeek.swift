import Foundation

/// A finished workout on a timeline: one of the user's own, or one of a training partner.
nonisolated protocol TimelineWorkout: Identifiable, Hashable {
    var title: String { get }
    var startedAt: Date { get }
    var duration: TimeInterval { get }
    var setCount: Int { get }
    var exercises: [WorkoutSummary.Exercise] { get }
}

/// One week of a timeline.
nonisolated struct TimelineWeek<Workout: TimelineWorkout>: Identifiable, Equatable {
    let start: Date
    /// The first moment of the next week.
    let end: Date
    var workouts: [Workout]
    var id: Date { start }

    var duration: TimeInterval { workouts.reduce(0) { $0 + $1.duration } }

    /// `This Week`, `Last Week`, or `Dec 7 – 13`, with the year once it is not this one.
    func name(now: Date = .now, calendar: Calendar = .current) -> String {
        if start <= now, now < end { return String(localized: "This Week") }
        if let week = calendar.date(byAdding: .weekOfYear, value: -1, to: now), start <= week, week < end {
            return String(localized: "Last Week")
        }
        let last = calendar.date(byAdding: .day, value: -1, to: end) ?? end
        let style = Date.IntervalFormatStyle.interval.day().month(.abbreviated)
        let isThisYear = calendar.isDate(start, equalTo: now, toGranularity: .year)
        return (start..<last).formatted(isThisYear ? style : style.year())
    }

    /// Groups workouts that are already sorted newest first.
    static func group(_ workouts: [Workout], calendar: Calendar = .current) -> [Self] {
        var weeks: [Self] = []
        for workout in workouts {
            // Not `DateInterval.contains`, which includes the end. That belongs to the next week.
            if let week = weeks.last, week.start <= workout.startedAt, workout.startedAt < week.end {
                weeks[weeks.count - 1].workouts.append(workout)
            } else {
                let week = calendar.dateInterval(of: .weekOfYear, for: workout.startedAt)
                weeks.append(Self(
                    start: week?.start ?? workout.startedAt, end: week?.end ?? workout.startedAt, workouts: [workout]))
            }
        }
        return weeks
    }
}

/// One week of the user's own history.
typealias HistoryWeek = TimelineWeek<WorkoutSummary>

extension HistoryWeek {
    /// Keeps only the workouts that match every word of `query`.
    nonisolated static func group(
        _ workouts: [WorkoutSummary], query: String, calendar: Calendar = .current
    ) -> [HistoryWeek] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return group(workouts.filter { $0.matches(words) }, calendar: calendar)
    }
}
