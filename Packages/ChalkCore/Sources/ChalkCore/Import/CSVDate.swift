import Foundation

/// Reads the date styles found in exports: `2024-03-04 18:05:32`, ISO 8601,
/// `22 Dec 2025, 08:00` and `Dec 22, 2025, 8:00 AM`.
/// All-number dates with slashes are refused, because day and month can't be told apart.
struct CSVDateReader {
    struct Result: Equatable {
        let date: Date
        /// The time as written, in one fixed style. It does not depend on the time zone of this device.
        let key: String
    }

    private let calendar: Calendar
    private var months: [String: Int] = [:]

    /// - Parameter locale: Month names in this language are understood as well as English ones.
    init(timeZone: TimeZone, locale: Locale) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
        for locale in [locale, Locale(identifier: "en_US_POSIX")] {
            var named = Calendar(identifier: .gregorian)
            named.locale = locale
            for names in [named.monthSymbols, named.shortMonthSymbols, named.standaloneMonthSymbols, named.shortStandaloneMonthSymbols] {
                for (index, name) in names.enumerated() { months[Self.monthKey(name)] = index + 1 }
            }
        }
    }

    func read(_ text: String) -> Result? {
        let text = text.trimmed
        if text.first?.isNumber == true, let match = text.wholeMatch(of: Self.iso) {
            let zone = match.7.flatMap { Self.zone(String($0)) }
            if match.7 != nil, zone == nil { return nil }
            return result(
                year: Int(match.1), month: Int(match.2), day: Int(match.3),
                hour: Int(match.4), minute: Int(match.5), second: match.6.map { Int($0) } ?? 0, zone: zone)
        }
        if let match = text.wholeMatch(of: Self.dayFirst) {
            return result(
                year: Int(match.3), month: months[Self.monthKey(String(match.2))], day: Int(match.1),
                hour: Self.hour(match.4, match.7), minute: Int(match.5), second: match.6.map { Int($0) } ?? 0)
        }
        if let match = text.wholeMatch(of: Self.monthFirst) {
            return result(
                year: Int(match.3), month: months[Self.monthKey(String(match.1))], day: Int(match.2),
                hour: Self.hour(match.4, match.7), minute: Int(match.5), second: match.6.map { Int($0) } ?? 0)
        }
        return nil
    }

    // `Regex` is not `Sendable`, but these are never changed.
    nonisolated(unsafe) private static let iso =
        /(\d{4})-(\d{2})-(\d{2})[ T](\d{1,2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?\s?(Z|[+-]\d{2}:?\d{2})?/
    nonisolated(unsafe) private static let dayFirst =
        /(\d{1,2})\.? ([^\d\s,]+),? (\d{4}),? (\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s([AaPp][Mm]))?/
    nonisolated(unsafe) private static let monthFirst =
        /([^\d\s,]+) (\d{1,2}),? (\d{4}),? (\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s([AaPp][Mm]))?/

    private static func monthKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    private static func hour(_ text: Substring, _ half: Substring?) -> Int? {
        guard let hour = Int(text) else { return nil }
        guard let half else { return hour }
        guard (1...12).contains(hour) else { return nil }
        return hour % 12 + (half.lowercased() == "pm" ? 12 : 0)
    }

    private static func zone(_ text: String) -> TimeZone? {
        if text == "Z" { return .gmt }
        let digits = text.filter(\.isNumber)
        guard let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)) else { return nil }
        return TimeZone(secondsFromGMT: (text.hasPrefix("-") ? -1 : 1) * (hours * 3600 + minutes * 60))
    }

    private func result(
        year: Int?, month: Int?, day: Int?, hour: Int?, minute: Int?, second: Int?, zone: TimeZone? = nil
    ) -> Result? {
        guard let year, let month, let day, let hour, let minute, let second,
              (1970...2200).contains(year), (0..<24).contains(hour), (0..<60).contains(minute), (0..<60).contains(second)
        else { return nil }
        var calendar = calendar
        if let zone { calendar.timeZone = zone }
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        // The calendar turns 31 February into March, so check that the day survived.
        guard let date = calendar.date(from: parts),
              calendar.dateComponents([.year, .month, .day], from: date) == DateComponents(year: year, month: month, day: day)
        else { return nil }
        func padded(_ number: Int, _ width: Int = 2) -> String {
            let text = String(number)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        let written = "\(padded(year, 4))-\(padded(month))-\(padded(day))"
        return Result(date: date, key: "\(written)T\(padded(hour)):\(padded(minute)):\(padded(second))")
    }
}
