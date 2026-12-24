import Foundation

/// Weeks in a row with at least one workout.
public struct WeeklyStreak: Hashable, Sendable {
    /// A week that has only just begun does not end the streak: until it is over, last week still counts.
    public let current: Int
    public let longest: Int

    public init(dates: some Sequence<Date>, now: Date, calendar: Calendar) {
        let trained = Set(dates.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start })

        func previousWeek(of start: Date) -> Date? {
            calendar.dateInterval(of: .weekOfYear, for: start.addingTimeInterval(-1))?.start
        }
        func length(endingAt last: Date?) -> Int {
            var length = 0
            var week = last
            while let start = week, trained.contains(start) {
                length += 1
                week = previousWeek(of: start)
            }
            return length
        }

        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        current = length(endingAt: thisWeek.flatMap { trained.contains($0) ? $0 : previousWeek(of: $0) })

        var longest = 0
        var run = 0
        var previous: Date?
        for week in trained.sorted() {
            run = previous != nil && previousWeek(of: week) == previous ? run + 1 : 1
            longest = max(longest, run)
            previous = week
        }
        self.longest = longest
    }
}
