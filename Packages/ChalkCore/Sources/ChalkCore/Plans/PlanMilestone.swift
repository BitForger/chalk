import Foundation

/// Whether a plan has been followed long enough to offer a review of it, and the facts to say so with.
/// Plain values in and out, so every rule can be tested without a database.
public struct PlanMilestone: Hashable, Sendable {
    public var isDue: Bool
    /// Whole weeks since counting started: the first workout counted, or the last review.
    public var weeks: Int
    /// Workouts counted since then.
    public var workouts: Int

    static let weeksNeeded = 8
    /// Time alone is not following a plan: every day of it must have come round this often.
    static let roundsNeeded = 4
    /// Longer than this without the plan and it is a fresh start: what came before is not "just finished".
    static let longestBreakDays = 8 * 7

    /// - Parameters:
    ///   - dayCount: Days in the plan.
    ///   - workoutDates: When finished workouts from the plan were done, in any order.
    ///   - lastReview: When a review was last answered or dismissed.
    public init(dayCount: Int, workoutDates: [Date], lastReview: Date?, now: Date, calendar: Calendar) {
        // Calendar days, so neither the time of day nor a clock change moves the date it falls due.
        func days(from start: Date, to end: Date) -> Int {
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)
            ).day ?? 0
        }
        let done = workoutDates.filter { $0 <= now }.sorted()

        // The first workout since the latest long break. Nothing, when that break is still going on.
        var first: Date?
        var previous: Date?
        for date in done {
            if previous.map({ days(from: $0, to: date) > Self.longestBreakDays }) ?? true { first = date }
            previous = date
        }
        if let previous, days(from: previous, to: now) > Self.longestBreakDays { first = nil }

        guard let first else {
            (isDue, weeks, workouts) = (false, 0, 0)
            return
        }
        let start = max(first, lastReview ?? first)
        let count = done.count { date in date >= first && lastReview.map { date > $0 } != false }
        let elapsed = max(0, days(from: start, to: now))
        workouts = count
        weeks = elapsed / 7
        isDue = dayCount > 0 && elapsed >= Self.weeksNeeded * 7 && count >= Self.roundsNeeded * dayCount
    }
}
