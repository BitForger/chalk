import Foundation

/// The only two things Chalk ever says about a cycle. Calendar guesses about ovulation and other
/// phases are unreliable, so there are no cases for them.
public enum CycleEstimate: Sendable, Equatable {
    /// A period is logged.
    case onPeriod
    /// Estimated from recent regular cycles.
    case periodDueSoon
    /// Say nothing. Every doubt ends here.
    case unknown
}

public enum CycleEstimator {
    /// How long after its start a logged period is still reported.
    static let maximumPeriodAge = 10
    /// Without a cycle start mark, a new cycle begins this many days after the last flow day.
    static let newCycleGap = 10
    static let cycleLengths = 21...35
    static let maximumVariation = 7
    static let minimumCycles = 3
    static let consideredCycles = 6
    /// Days until the expected start. Negative when it is late.
    static let dueWindow = -2...3
    /// Cycles take a while to settle after hormonal contraception or breastfeeding.
    static let daysToSettle = 90
    static let daysAfterPregnancy = 180
    private static let historyDays = 400

    public static func estimate(_ data: CycleData, now: Date, calendar: Calendar = .current) -> CycleEstimate {
        // Calendar dates numbered in GMT, where every day is as long as the next, so neither DST nor the
        // time of day can shift a count. Gregorian, so eras of other calendars do not come into it.
        var local = Calendar(identifier: .gregorian)
        local.timeZone = calendar.timeZone
        var flat = Calendar(identifier: .gregorian)
        flat.timeZone = .gmt
        func day(_ date: Date) -> Int {
            let parts = local.dateComponents([.year, .month, .day], from: date)
            let noon = flat.date(from: parts).map { $0.timeIntervalSinceReferenceDate + 43_200 } ?? 0
            return Int((noon / 86_400).rounded(.down))
        }
        let today = day(now)

        func isRecent(_ span: CycleData.Span, within days: Int) -> Bool { day(span.end) >= today - days }
        if data.pregnancies.contains(where: { isRecent($0, within: daysAfterPregnancy) }) { return .unknown }

        var flowDays: Set<Int> = []
        var marked: Set<Int> = []
        var unmarked: Set<Int> = []
        for flow in data.flow where flow.level != .noFlow {
            let first = day(flow.start)
            // A sample ending at midnight does not cover the day that begins there.
            let last = min(day(max(flow.start, flow.end.addingTimeInterval(-1))), today)
            let earliest = max(first, today - historyDays)
            guard earliest <= last else { continue }
            flowDays.formUnion(earliest...last)
            switch flow.isCycleStart {
            case true?: marked.insert(first)
            case false?: unmarked.formUnion(earliest...last)
            case nil: break
            }
        }
        let starts = cycleStarts(flowDays, marked: marked, unmarked: unmarked)

        if let lastFlow = flowDays.max(), today - lastFlow <= 1,
            let start = starts.last, today - start <= maximumPeriodAge {
            return .onPeriod
        }

        // Any contraceptive, because every kind Health records is or may be hormonal.
        let factors = data.contraceptives.map(\.span) + data.lactation
        if factors.contains(where: { isRecent($0, within: daysToSettle) }) { return .unknown }
        if let newest = data.menopause.map({ day($0.date) }).max(),
            data.menopause.contains(where: { day($0.date) == newest && $0.state != .neither }) {
            return .unknown
        }

        // Cycles from before or during any of these say nothing about the ones now.
        let cutoff = (factors + data.pregnancies).map { day($0.end) }.max() ?? .min
        return isDueSoon(starts.filter { $0 > cutoff }, today: today) ? .periodDueSoon : .unknown
    }

    /// A mark always counts. Without one, a long enough break does, unless the log says it is no start.
    /// Marks a day or two apart are the same start logged twice, for example by two apps.
    private static func cycleStarts(_ flowDays: Set<Int>, marked: Set<Int>, unmarked: Set<Int>) -> [Int] {
        var starts: [Int] = []
        var previousFlow: Int?
        var previousStart: Int?
        for day in flowDays.sorted() {
            let afterBreak = previousFlow.map { day - $0 >= newCycleGap } ?? true
            if marked.contains(day) || (afterBreak && !unmarked.contains(day)) {
                if previousStart.map({ day - $0 > 2 }) ?? true { starts.append(day) }
                previousStart = day
            }
            previousFlow = day
        }
        return starts
    }

    /// A period that was never logged makes the next one look long overdue, which the window rejects.
    private static func isDueSoon(_ starts: [Int], today: Int) -> Bool {
        let lengths = zip(starts.dropFirst(), starts).map { $0 - $1 }.suffix(consideredCycles).sorted()
        guard let last = starts.last, lengths.count >= minimumCycles,
            let shortest = lengths.first, let longest = lengths.last,
            cycleLengths.contains(shortest), cycleLengths.contains(longest),
            longest - shortest <= maximumVariation
        else { return false }
        let median = (lengths[(lengths.count - 1) / 2] + lengths[lengths.count / 2] + 1) / 2
        return dueWindow.contains(last + median - today)
    }
}
