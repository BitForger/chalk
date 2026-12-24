import Foundation

/// Turns typed targets into stored values and back.
public enum RoutineInput {
    /// Reads a number typed with either `.` or `,`, or the locale's own separator, as the decimal separator.
    /// Returns `nil` when there are no digits. Other characters are ignored.
    public static func decimal(_ text: String, locale: Locale = .current) -> Double? {
        let separators: Set<Character> = [".", ",", locale.decimalSeparator?.first ?? "."]
        let last = text.lastIndex(where: separators.contains)
        var number = ""
        for index in text.indices {
            if index == last { number.append(".") } else if let digit = text[index].wholeNumberValue { number += "\(digit)" }
        }
        guard number.contains(where: \.isNumber) else { return nil }
        return Double(number)
    }

    /// The text to edit, with at most two decimals and no grouping so it can always be read back.
    public static func text(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(locale))
    }

    /// Reads a whole number of up to four digits.
    public static func count(_ text: String) -> Int? {
        Int(text.compactMap(\.wholeNumberValue).prefix(4).map(String.init).joined())
    }

    /// Shapes typed digits like a timer, filling from the right: `130` becomes `1:30`.
    public static func clock(typed text: String) -> String {
        let digits = Array(text.compactMap(\.wholeNumberValue).drop { $0 == 0 }.prefix(6))
        guard !digits.isEmpty else { return "" }
        let padded = Array(repeating: 0, count: max(0, 3 - digits.count)) + digits
        var result = ""
        for (index, digit) in padded.enumerated() {
            let remaining = padded.count - index
            if index > 0, remaining == 2 || remaining == 4 { result += ":" }
            result += "\(digit)"
        }
        return result
    }

    /// Seconds in `1:30` or `1:02:03`. Returns `nil` for nothing or zero.
    public static func seconds(clock text: String) -> Double? {
        let total = text.split(separator: ":").reduce(0) { $0 * 60 + (count(String($1)) ?? 0) }
        return total > 0 ? Double(total) : nil
    }

    /// Distances follow the region: miles where road signs use them, kilometers elsewhere.
    public static func distanceUnit(for locale: Locale = .current) -> UnitLength {
        locale.measurementSystem == .metric ? .kilometers : .miles
    }
}
