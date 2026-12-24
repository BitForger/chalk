import Foundation

/// Finds exercise names by the words the user typed, in any order.
///
/// Names write the same thing as "Pullups", "Pull-Up" and "Pull Up", so a hyphen counts as nothing or as a space.
/// A hyphenated word stays together: "t-bar" must not match every name with a T and a bar.
struct ExerciseNameSearch {
    private struct Word {
        let joined: String
        /// Only for hyphenated words. Starts with a space, to match at the start of a word.
        let spaced: String?
    }

    private let words: [Word]
    private let joinedQuery: String
    private let spacedQuery: String

    init(_ query: String) {
        words = query.split(whereSeparator: \.isWhitespace).compactMap { word in
            let parts = word.split(separator: "-")
            guard !parts.isEmpty else { return nil }
            return Word(joined: parts.joined(), spaced: parts.count > 1 ? " " + parts.joined(separator: " ") : nil)
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        joinedQuery = trimmed.replacing("-", with: "")
        spacedQuery = trimmed.replacing("-", with: " ")
    }

    var isEmpty: Bool { words.isEmpty }

    func matches(_ name: String) -> Bool {
        let joined = name.replacing("-", with: "")
        return words.allSatisfy { word in
            if joined.localizedStandardContains(word.joined) { return true }
            guard let spaced = word.spaced else { return false }
            return (" " + name.replacing("-", with: " ")).localizedStandardContains(spaced)
        }
    }

    /// Whether the name begins with everything that was typed.
    func isPrefix(of name: String) -> Bool {
        let options: String.CompareOptions = [.anchored, .caseInsensitive, .diacriticInsensitive]
        return name.replacing("-", with: "").range(of: joinedQuery, options: options) != nil
            || name.replacing("-", with: " ").range(of: spacedQuery, options: options) != nil
    }
}
