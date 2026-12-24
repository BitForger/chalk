import ChalkCore
import Foundation

/// One headed group in the exercise list.
struct ExerciseSection: Identifiable, Equatable {
    enum Kind: Hashable {
        case recent, favorites, results
        case letter(String)
    }

    /// A recent or favourite exercise is listed again under its letter, so rows need more than the exercise ID.
    struct Entry: Identifiable, Equatable {
        struct ID: Hashable {
            let section: Kind
            let exercise: String
        }

        let id: ID
        let exercise: ExerciseDefinition
    }

    let id: Kind
    let entries: [Entry]

    init(_ kind: Kind, _ exercises: [ExerciseDefinition]) {
        id = kind
        entries = exercises.map { Entry(id: .init(section: kind, exercise: $0.id), exercise: $0) }
    }

    /// Recently used, then favourites, then everything by first letter.
    /// While searching there is one flat list with the likeliest matches first.
    static func sections(
        for filter: ExerciseFilter, in library: ExerciseLibrary, recentIDs: [String]
    ) -> [ExerciseSection] {
        let matches = filter.matches(in: library)
        guard !matches.isEmpty else { return [] }
        if filter.isSearching {
            return [ExerciseSection(.results, ranked(matches, for: filter, in: library, recentIDs: recentIDs))]
        }

        let byID = Dictionary(matches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = recentIDs.compactMap { byID[$0] }
        let favorites = filter.favoritesOnly ? [] : matches.filter { library.isFavorite($0.id) }

        var letters: [String] = []
        var groups: [String: [ExerciseDefinition]] = [:]
        for exercise in matches {
            let letter = indexLetter(of: exercise.name)
            if groups[letter] == nil { letters.append(letter) }
            groups[letter, default: []].append(exercise)
        }
        return [ExerciseSection(.recent, recent), ExerciseSection(.favorites, favorites)].filter { !$0.entries.isEmpty }
            + letters.map { ExerciseSection(.letter($0), groups[$0] ?? []) }
    }

    /// Exercises the user already uses come first, then names that begin with the search text, then the rest by name.
    private static func ranked(
        _ matches: [ExerciseDefinition], for filter: ExerciseFilter, in library: ExerciseLibrary, recentIDs: [String]
    ) -> [ExerciseDefinition] {
        let recent = Set(recentIDs)
        var known: [ExerciseDefinition] = [], leading: [ExerciseDefinition] = [], rest: [ExerciseDefinition] = []
        for exercise in matches {
            if recent.contains(exercise.id) || library.isFavorite(exercise.id) {
                known.append(exercise)
            } else if exercise.name.range(
                of: filter.trimmedQuery, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil {
                leading.append(exercise)
            } else {
                rest.append(exercise)
            }
        }
        return known + leading + rest
    }

    static func indexLetter(of name: String) -> String {
        guard let first = name.first, first.isLetter else { return "#" }
        return String(first).folding(options: .diacriticInsensitive, locale: .current).localizedUppercase
    }
}
