import Foundation

/// A number being typed. Remembers the stored value, so text the user leaves alone gives back exactly
/// that value and not a rounded copy.
struct NumberDraft: Equatable {
    private let original: Double?
    private let originalText: String
    private let locale: Locale
    var text: String

    /// `shown` is the stored value in the unit the user sees.
    init(stored: Double?, shown: Double?, decimals: Int = 2, locale: Locale = .current) {
        self.locale = locale
        original = stored
        originalText = shown?.formatted(
            .number.grouping(.never).precision(.fractionLength(0...decimals)).locale(locale)) ?? ""
        text = originalText
    }

    var isEdited: Bool { text != originalText }

    /// The value to store, or `nil` if the field was emptied.
    func value(toStored convert: (Double) -> Double = { $0 }) throws -> Double? {
        guard isEdited else { return original }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        guard let number = Self.parse(trimmed, locale: locale) else { throw WorkoutDraftError.notANumber(trimmed) }
        return convert(number)
    }

    /// Accepts a comma, a point or the Arabic separator whatever the locale, since the keyboard need not
    /// match it. The one ambiguous case, `1,000` where the comma groups thousands, is refused, not guessed.
    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        if let mark = text.firstIndex(where: { !$0.isNumber }), String(text[mark]) == locale.groupingSeparator,
           text.distance(from: mark, to: text.endIndex) == 4 {
            return nil
        }
        var plain = ""
        for character in text {
            if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                plain.append(String(digit))
            } else if ".,٫".contains(character), !plain.contains(".") {
                plain.append(".")
            } else {
                return nil
            }
        }
        return Double(plain)
    }
}
