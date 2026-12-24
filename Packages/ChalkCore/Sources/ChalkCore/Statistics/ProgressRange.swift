import Foundation

/// How far back a progress chart goes.
public enum ProgressRange: Sendable, CaseIterable, Identifiable {
    case threeMonths, sixMonths, year, all
    public var id: Self { self }

    /// The first day shown, or `nil` for everything.
    public func start(now: Date, calendar: Calendar) -> Date? {
        let months: Int
        switch self {
        case .threeMonths: months = 3
        case .sixMonths: months = 6
        case .year: months = 12
        case .all: return nil
        }
        return calendar.date(byAdding: .month, value: -months, to: calendar.startOfDay(for: now))
    }
}
