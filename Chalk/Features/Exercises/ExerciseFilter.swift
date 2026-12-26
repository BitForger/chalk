import ChalkCore
import Foundation

/// What the user typed and chose to narrow down the exercise list.
struct ExerciseFilter: Equatable {
    var query = ""
    var muscle: Muscle?
    var equipment: Equipment?
    var favoritesOnly = false

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isSearching: Bool { !ExerciseNameSearch(query).isEmpty }

    /// Whether anything besides the search text narrows the list.
    var hasFilters: Bool { muscle != nil || equipment != nil || favoritesOnly }

    /// Removes the filters but keeps the search text.
    mutating func clearFilters() { self = ExerciseFilter(query: query) }

    func matches(in library: ExerciseLibrary) -> [ExerciseDefinition] {
        let search = ExerciseNameSearch(query)
        return library.search("", muscle: muscle, equipment: equipment, favoritesOnly: favoritesOnly)
            .filter { $0.allNames.contains(where: search.matches) }
    }
}
