import Foundation
import Testing
@testable import ChalkCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
}()

private func date(_ month: Int, _ day: Int, hour: Int = 18, year: Int = 2026) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

private func after(_ start: Date, days: Int) -> Date {
    calendar.date(byAdding: .day, value: days, to: start)!
}

/// Every `spacing` days from `start`.
private func workouts(_ count: Int, from start: Date, every spacing: Int) -> [Date] {
    (0..<count).map { after(start, days: $0 * spacing) }
}

private func milestone(_ dates: [Date], days: Int = 3, review: Date? = nil, now: Date) -> PlanMilestone {
    PlanMilestone(dayCount: days, workoutDates: dates, lastReview: review, now: now, calendar: calendar)
}

struct PlanMilestoneTests {
    private let start = date(1, 5)

    @Test func dueAtExactlyEightWeeksAndNotTheDayBefore() {
        let dates = workouts(24, from: start, every: 2)
        #expect(!milestone(dates, now: after(start, days: 55)).isDue)
        let due = milestone(dates, now: after(start, days: 56))
        #expect(due.isDue && due.weeks == 8 && due.workouts == 24)
    }

    /// The clocks move forward on March 8, so eight weeks here is an hour short of 56 full days.
    @Test(arguments: [(2, 1), (10, 1)])
    func countsCalendarDaysAcrossAClockChange(month: Int, day: Int) {
        let start = date(month, day, hour: 20)
        let dates = workouts(20, from: start, every: 2)
        let lastDay = calendar.startOfDay(for: after(start, days: 56))
        #expect(milestone(dates, now: lastDay).isDue)
        #expect(!milestone(dates, now: lastDay.addingTimeInterval(-60)).isDue)
    }

    @Test func needsFourRounds() {
        let now = after(start, days: 70)
        #expect(!milestone(workouts(11, from: start, every: 6), now: now).isDue)
        #expect(milestone(workouts(12, from: start, every: 6), now: now).isDue)
    }

    @Test func rareTrainerIsDueOnceTheRoundsAreDone() {
        let dates = workouts(12, from: start, every: 21)
        #expect(!milestone(Array(dates.prefix(11)), now: dates[10]).isDue)
        #expect(milestone(dates, now: dates[11]).isDue)
    }

    @Test func aLongBreakStartsOver() {
        let before = workouts(14, from: start, every: 2)
        let back = date(9, 1)
        #expect(!milestone(before, now: back).isDue)
        let returned = milestone(before + [back], now: back)
        #expect(!returned.isDue && returned.workouts == 1 && returned.weeks == 0)
        let again = before + workouts(12, from: back, every: 5)
        #expect(milestone(again, now: after(back, days: 56)).isDue)
    }

    @Test func anotherEightWeeksAfterAReview() {
        let dates = workouts(60, from: start, every: 2)
        let review = after(start, days: 60)
        #expect(!milestone(dates, review: review, now: after(review, days: 55)).isDue)
        let due = milestone(dates, review: review, now: after(review, days: 56))
        #expect(due.isDue && due.weeks == 8 && due.workouts == 28)
        #expect(!milestone(Array(dates.prefix(40)), review: review, now: after(review, days: 56)).isDue)
    }

    @Test func nothingToReviewWithoutWorkoutsOrDays() {
        #expect(milestone([], now: start) == milestone([], review: date(1, 1), now: date(12, 1)))
        #expect(!milestone([], now: start).isDue)
        #expect(!milestone(workouts(30, from: start, every: 2), days: 0, now: after(start, days: 60)).isDue)
    }

    @Test func orderAndFutureDatesDoNotMatter() {
        let dates = workouts(24, from: start, every: 2)
        let now = after(start, days: 56)
        #expect(milestone(dates.reversed() + [after(now, days: 3)], now: now) == milestone(dates, now: now))
    }
}
