import ChalkCore
import Foundation
import Testing

@Suite struct CycleEstimatorTests {
    typealias Flow = CycleData.Flow
    typealias Span = CycleData.Span

    let calendar: Calendar
    let now: Date

    init() {
        calendar = Self.calendar("Europe/Stockholm")
        now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 18))!
    }

    static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// Noon, so many days before `now`. Negative is in the future.
    func daysAgo(_ days: Int) -> Date {
        calendar.date(byAdding: .day, value: -days, to: calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)!)!
    }

    func day(_ ago: Int, start: Bool? = false, level: Flow.Level = .medium) -> Flow {
        Flow(start: daysAgo(ago), end: daysAgo(ago), isCycleStart: start, level: level)
    }

    /// Four days of flow for each start, the first one marked.
    func periods(_ starts: [Int], marked: Bool = true) -> [Flow] {
        starts.flatMap { start in
            (0..<4).filter { start - $0 >= 0 }.map { day(start - $0, start: marked ? $0 == 0 : nil) }
        }
    }

    func estimate(_ data: CycleData) -> CycleEstimate {
        CycleEstimator.estimate(data, now: now, calendar: calendar)
    }

    func estimate(_ flow: [Flow]) -> CycleEstimate { estimate(CycleData(flow: flow)) }

    /// Cycles of 28 days with the next one due in two days.
    var due: [Flow] { periods([110, 82, 54, 26]) }

    func span(endedDaysAgo: Int) -> Span { Span(start: daysAgo(endedDaysAgo + 30), end: daysAgo(endedDaysAgo)) }

    @Test func nothingLoggedIsUnknown() { #expect(estimate([]) == .unknown) }

    // MARK: On period

    @Test func flowTodayOrYesterdayIsAPeriod() {
        #expect(estimate([day(0, start: true)]) == .onPeriod)
        #expect(estimate([day(1, start: true)]) == .onPeriod)
        #expect(estimate([day(2, start: true)]) == .unknown)
        #expect(estimate([day(0, start: nil)]) == .onPeriod)
    }

    @Test func noFlowIsNotAPeriod() {
        #expect(estimate([day(0, start: true, level: .noFlow)]) == .unknown)
    }

    @Test func periodMustHaveBegunAboutTenDaysAgoAtMost() {
        func running(_ length: Int) -> [Flow] { (0...length).map { day($0, start: $0 == length) } }
        #expect(estimate(running(10)) == .onPeriod)
        #expect(estimate(running(11)) == .unknown)
    }

    @Test func oneSampleCanCoverSeveralDays() {
        let flow = Flow(start: daysAgo(4), end: daysAgo(1), isCycleStart: true)
        #expect(estimate([flow]) == .onPeriod)
        let midnight = calendar.startOfDay(for: daysAgo(1))
        let ended = Flow(start: calendar.startOfDay(for: daysAgo(3)), end: midnight, isCycleStart: true)
        #expect(estimate([ended]) == .unknown)
    }

    @Test func futureSamplesAreIgnored() {
        #expect(estimate([day(-1, start: true)]) == .unknown)
        #expect(estimate(due + [day(-2, start: true)]) == .periodDueSoon)
    }

    // MARK: Due soon

    @Test(arguments: [(31, CycleEstimate.unknown), (30, .periodDueSoon), (28, .periodDueSoon),
        (25, .periodDueSoon), (24, .unknown)])
    func dueFromTwoDaysLateToThreeDaysAhead(sinceLast: Int, expected: CycleEstimate) {
        let starts = (0..<4).map { sinceLast + (3 - $0) * 28 }
        #expect(estimate(periods(starts)) == expected)
    }

    @Test func needsThreeCompleteCycles() {
        #expect(estimate(periods([82, 54, 26])) == .unknown)
        #expect(estimate(due) == .periodDueSoon)
    }

    @Test func cyclesMustBeBetween21And35Days() {
        func regular(_ length: Int) -> CycleEstimate {
            estimate(periods((0..<4).map { length - 1 + (3 - $0) * length }))
        }
        #expect(regular(20) == .unknown)
        #expect(regular(21) == .periodDueSoon)
        #expect(regular(35) == .periodDueSoon)
        #expect(regular(36) == .unknown)
    }

    @Test func cyclesMayVaryBySevenDays() {
        // Lengths 25, 32, 28 and then 25, 33, 28. Due in two days.
        #expect(estimate(periods([111, 86, 54, 26])) == .periodDueSoon)
        #expect(estimate(periods([112, 87, 54, 26])) == .unknown)
    }

    @Test func aMissedLogIsNotSmoothedOver() {
        #expect(estimate(periods([138, 110, 54, 26])) == .unknown)
        // Nothing logged for the last expected period.
        #expect(estimate(periods([138, 110, 82, 54])) == .unknown)
    }

    @Test func onlyRecentCyclesCount() {
        #expect(estimate(periods([250, 180, 152, 124, 96, 68, 40, 12].map { $0 + 14 })) == .periodDueSoon)
    }

    @Test func gapsStartCyclesWhenUnmarked() {
        #expect(estimate(periods([110, 82, 54, 26], marked: false)) == .periodDueSoon)
        // Ten days after the last flow day is a new cycle, nine is not.
        #expect(estimate([day(11, start: nil), day(1, start: nil)]) == .onPeriod)
        #expect(estimate([day(19, start: nil), day(10, start: nil), day(1, start: nil)]) == .unknown)
    }

    @Test func bleedingMarkedAsNoStartDoesNotBeginACycle() {
        #expect(estimate(due + [day(12, start: false)]) == .periodDueSoon)
    }

    @Test func severalAppsLoggingTheSamePeriodCountOnce() {
        let others = periods([110, 82, 54, 26], marked: false) + periods([109, 81, 54, 25])
        #expect(estimate(due + due + others) == .periodDueSoon)
    }

    // MARK: Reasons to stay quiet

    @Test(arguments: CycleData.Contraceptive.Kind.allCases)
    func contraceptionStopsTheEstimateButNotALoggedPeriod(kind: CycleData.Contraceptive.Kind) {
        let contraceptive = [CycleData.Contraceptive(kind: kind, span: Span(start: daysAgo(300), end: .distantFuture))]
        #expect(estimate(CycleData(flow: due, contraceptives: contraceptive)) == .unknown)
        #expect(estimate(CycleData(flow: [day(0, start: true)], contraceptives: contraceptive)) == .onPeriod)
    }

    @Test func cyclesFromDuringContraceptionDoNotCount() {
        func stopped(_ ago: Int) -> CycleEstimate {
            let contraceptive = CycleData.Contraceptive(kind: .oral, span: span(endedDaysAgo: ago))
            return estimate(CycleData(flow: periods([138, 110, 82, 54, 26]), contraceptives: [contraceptive]))
        }
        #expect(stopped(90) == .unknown)
        #expect(stopped(111) == .periodDueSoon)
        #expect(stopped(109) == .unknown)
    }

    @Test func pregnancySilencesEverything() {
        let flow = due + [day(0, start: true)]
        let ongoing = Span(start: daysAgo(60), end: .distantFuture)
        #expect(estimate(CycleData(flow: flow, pregnancies: [ongoing])) == .unknown)
        #expect(estimate(CycleData(flow: flow, pregnancies: [span(endedDaysAgo: 180)])) == .unknown)
        #expect(estimate(CycleData(flow: flow, pregnancies: [span(endedDaysAgo: 181)])) == .onPeriod)
    }

    @Test func lactationStopsTheEstimate() {
        #expect(estimate(CycleData(flow: due, lactation: [span(endedDaysAgo: 30)])) == .unknown)
        #expect(estimate(CycleData(flow: due, lactation: [span(endedDaysAgo: 200)])) == .periodDueSoon)
    }

    @Test(arguments: [CycleData.Menopause.State.menopause, .perimenopause])
    func menopauseStopsTheEstimate(state: CycleData.Menopause.State) {
        let logged = CycleData.Menopause(state: state, date: daysAgo(200))
        #expect(estimate(CycleData(flow: due, menopause: [logged])) == .unknown)
        let newer = CycleData.Menopause(state: .neither, date: daysAgo(100))
        #expect(estimate(CycleData(flow: due, menopause: [logged, newer])) == .periodDueSoon)
    }

    // MARK: Calendars

    /// Santiago skips midnight when clocks go forward, Stockholm does not.
    @Test(arguments: [("Europe/Stockholm", 3, 29), ("America/Santiago", 9, 6), ("Pacific/Auckland", 9, 27)])
    func daylightSavingDoesNotShiftDays(zone: String, month: Int, dayOfMonth: Int) throws {
        let calendar = Self.calendar(zone)
        let change = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: dayOfMonth, hour: 12)))
        func date(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: change)! }
        func flow(_ offset: Int) -> Flow {
            let start = calendar.startOfDay(for: date(offset))
            return Flow(start: start, end: start, isCycleStart: true)
        }
        #expect(CycleEstimator.estimate(CycleData(flow: [flow(-1)]), now: date(0), calendar: calendar) == .onPeriod)
        #expect(CycleEstimator.estimate(CycleData(flow: [flow(-1)]), now: date(1), calendar: calendar) == .unknown)
        // Due three days after `now`, then four.
        let data = CycleData(flow: [-84, -56, -28, 0].map(flow))
        #expect(CycleEstimator.estimate(data, now: date(25), calendar: calendar) == .periodDueSoon)
        #expect(CycleEstimator.estimate(data, now: date(24), calendar: calendar) == .unknown)
    }

    @Test func daysFollowTheGivenTimeZone() {
        // 23:30 UTC on June 13 is June 14 in Stockholm and June 13 in Los Angeles. `now` is June 15.
        let logged = Calendar(identifier: .gregorian).date(
            from: DateComponents(timeZone: .gmt, year: 2026, month: 6, day: 13, hour: 23, minute: 30))!
        let data = CycleData(flow: [Flow(start: logged, end: logged, isCycleStart: true)])
        #expect(estimate(data) == .onPeriod)
        #expect(CycleEstimator.estimate(data, now: now, calendar: Self.calendar("America/Los_Angeles")) == .unknown)
    }

    @Test func calendarsWithErasCountTheSame() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = calendar.timeZone
        #expect(CycleEstimator.estimate(CycleData(flow: due), now: now, calendar: japanese) == .periodDueSoon)
    }
}
