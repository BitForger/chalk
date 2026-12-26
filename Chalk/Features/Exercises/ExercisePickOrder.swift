import Observation

/// The exercises chosen in the picker, in the order they were tapped.
/// A separate object so that choosing one updates the visible rows without filtering the list again.
@Observable
final class ExercisePickOrder {
    private(set) var ids: [String]

    init(_ ids: [String] = []) { self.ids = ids }

    func toggle(_ id: String) {
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) } else { ids.append(id) }
    }

    /// Counted from 1, or `nil` when not chosen.
    func position(of id: String) -> Int? { ids.firstIndex(of: id).map { $0 + 1 } }

    /// Drops exercises that were deleted while the picker was open.
    func keep(where isIncluded: (String) -> Bool) { ids.removeAll { !isIncluded($0) } }
}
