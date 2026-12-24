import Foundation

/// The text fields of the routine editor, for keyboard focus.
enum RoutineField: Hashable {
    case name, notes
    case exerciseNotes(UUID)
    case weight(UUID), repsLower(UUID), repsUpper(UUID), duration(UUID), distance(UUID)
}
