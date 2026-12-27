import ChalkCore
import Foundation

/// Turns stored set values into text for entry fields and back, in the user's units and locale.
struct SetEntryFormat: Equatable {
    var weightUnit: WeightUnit
    var locale: Locale = .current

    enum Parsed: Equatable {
        case empty
        /// In stored units: kilograms, repetitions, seconds or metres.
        case number(Double)
        case invalid
    }

    // MARK: Units

    private var usesMiles: Bool { locale.measurementSystem != .metric }
    private var metersPerDistanceUnit: Double { usesMiles ? 1609.344 : 1000 }
    var distanceSymbol: String { usesMiles ? "mi" : "km" }

    func title(for value: SetEntryValue, style: TrackingStyle) -> String {
        switch value {
        case .weight: style == .bodyweightReps ? "+\(weightUnit.symbol)" : weightUnit.symbol
        case .reps: String(localized: "Reps")
        case .duration: String(localized: "Time")
        case .distance: distanceSymbol
        }
    }

    /// The word under a large number.
    func unit(for value: SetEntryValue, style: TrackingStyle) -> String {
        switch value {
        case .weight: style == .bodyweightReps ? String(localized: "\(weightUnit.symbol) added") : weightUnit.symbol
        case .reps: String(localized: "reps")
        case .duration: String(localized: "time")
        case .distance: distanceSymbol
        }
    }

    func accessibilityName(for value: SetEntryValue, style: TrackingStyle) -> String {
        switch value {
        case .weight:
            style == .bodyweightReps
                ? String(localized: "Added weight in \(weightUnit.symbol)") : String(localized: "Weight in \(weightUnit.symbol)")
        case .reps: String(localized: "Reps")
        case .duration: String(localized: "Time")
        case .distance: String(localized: "Distance in \(distanceSymbol)")
        }
    }

    private func displayed(_ stored: Double, _ value: SetEntryValue) -> Double {
        switch value {
        case .weight: weightUnit.value(fromKilograms: stored)
        case .distance: stored / metersPerDistanceUnit
        case .reps, .duration: stored
        }
    }

    // MARK: Text

    /// Text for a field. It has no grouping separators, so it can be edited and read back.
    func text(_ stored: Double?, for value: SetEntryValue) -> String {
        guard let stored else { return "" }
        if value == .duration { return stored.clock }
        return displayed(stored, value)
            .formatted(.number.grouping(.never).precision(.fractionLength(0...2)).locale(locale))
    }

    /// Cleans up text while the user types. Times fill in from the right: 1, 3, 0 becomes 1:30.
    func typed(_ text: String, for value: SetEntryValue) -> String {
        guard value == .duration else { return text }
        let digits = text.compactMap(\.wholeNumberValue).drop { $0 == 0 }.suffix(6)
        guard !digits.isEmpty else { return "" }
        var padded = (Array(repeating: 0, count: max(0, 3 - digits.count)) + digits).map(String.init)
        padded.insert(":", at: padded.count - 2)
        if padded.count > 5 { padded.insert(":", at: padded.count - 5) }
        return padded.joined()
    }

    func parse(_ text: String, for value: SetEntryValue) -> Parsed {
        let text = text.filter { !$0.isWhitespace }
        // A separator on its own is the start of a number such as .5
        guard !text.isEmpty, text != ".", text != "," else { return .empty }
        if value == .duration { return parseClock(text) }
        guard let number = decimal(text), number <= 99_999 else { return .invalid }
        switch value {
        case .weight: return .number(weightUnit.kilograms(from: number))
        case .distance: return .number(number * metersPerDistanceUnit)
        case .reps, .duration: return number == number.rounded() ? .number(number) : .invalid
        }
    }

    private func parseClock(_ text: String) -> Parsed {
        var seconds = 0
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 3 else { return .invalid }
        for part in parts {
            var number = 0
            for character in part {
                guard let digit = character.wholeNumberValue, number < 100_000 else { return .invalid }
                number = number * 10 + digit
            }
            seconds = seconds * 60 + number
        }
        return .number(Double(seconds))
    }

    /// Accepts a point or a comma whatever the locale, since hardware keyboards and pasted text vary.
    private func decimal(_ text: String) -> Double? {
        let separators: Set<Character> = [".", ",", "٫"]
        let own = Character(locale.decimalSeparator ?? ".")
        let endsInThreeDigits = text.count > 4 && text.suffix(3).allSatisfy { $0.wholeNumberValue != nil }
        var normalized = ""
        for (offset, character) in text.enumerated() {
            if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                normalized += String(digit)
            } else if separators.contains(character) || character == own {
                guard !normalized.contains(".") else { return nil }
                // The other separator followed by three digits is pasted grouping, as in 1,000.
                let isGrouping = character != own && endsInThreeDigits && text.count - offset == 4 && normalized != "0"
                if !isGrouping { normalized += "." }
            } else {
                return nil
            }
        }
        return Double(normalized.hasPrefix(".") ? "0" + normalized : normalized)
    }

    // MARK: Steps

    /// `stored` moved one step up or down, never below zero.
    /// - Parameter weightStep: One step of weight in `weightUnit`. The usual one of a barbell when left out.
    func stepped(_ stored: Double?, for value: SetEntryValue, up: Bool, weightStep: Double? = nil) -> Double {
        let step: Double = switch value {
        case .weight: weightUnit.kilograms(from: weightStep ?? weightUnit.barbellStep)
        case .reps: 1
        case .duration: 5
        case .distance: metersPerDistanceUnit / 10
        }
        return max(0, (stored ?? 0) + (up ? step : -step))
    }

    // MARK: Summaries

    /// One line for a finished set, such as `80 × 5`. Units are left out because the columns show them.
    func summary(of set: LoggedSetValues, style: TrackingStyle) -> String? {
        let reps = set[.reps].map { text($0, for: .reps) }
        switch style {
        case .weightAndReps, .bodyweightReps:
            guard let weight = set[.weight], weight > 0 else { return reps }
            let prefix = style == .bodyweightReps ? "+" : ""
            return "\(prefix)\(text(weight, for: .weight)) × \(reps ?? "–")"
        case .duration:
            return set[.duration].map { text($0, for: .duration) }
        case .distanceAndDuration:
            let parts = [
                set[.distance].map { "\(text($0, for: .distance)) \(distanceSymbol)" },
                set[.duration].map { text($0, for: .duration) },
            ].compactMap(\.self)
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
    }
}
