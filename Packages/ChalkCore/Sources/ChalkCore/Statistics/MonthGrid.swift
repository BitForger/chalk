import Foundation

/// The days of one month, laid out in weeks that begin on the calendar's first weekday.
public struct MonthGrid: Identifiable, Hashable, Sendable {
    public let start: Date
    /// Empty cells before the first day.
    public let leadingBlanks: Int
    /// The first moment of every day.
    public let days: [Date]
    public var id: Date { start }

    public init(containing date: Date, calendar: Calendar) {
        start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        leadingBlanks = (weekday - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 0
        days = (0..<count).compactMap { [start] offset in
            calendar.date(byAdding: .day, value: offset, to: start).map(calendar.startOfDay)
        }
    }

    /// `count` months, oldest first, ending with the one `monthsAgo` before `date`.
    public static func months(
        _ count: Int, endingMonthsAgo monthsAgo: Int, before date: Date, calendar: Calendar
    ) -> [MonthGrid] {
        let current = calendar.dateInterval(of: .month, for: date)?.start ?? date
        return (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .month, value: -(offset + monthsAgo), to: current)
                .map { MonthGrid(containing: $0, calendar: calendar) }
        }
    }
}
