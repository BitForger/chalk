import Foundation

/// The text fields of the routine editor, for keyboard focus.
enum RoutineField: Hashable {
    case name, notes
    case exerciseNotes(UUID)
    /// Of an exercise.
    case rangeLower(UUID), rangeUpper(UUID)
    /// Of a set.
    case weight(UUID), reps(UUID), duration(UUID), distance(UUID)
}
