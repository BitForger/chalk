import Foundation

/// Screens Home can push. Workouts are passed by ID, since one may be deleted while it is on the stack.
enum HomeRoute: Hashable {
    case workout(UUID)
    /// The first moment of a day with several workouts.
    case day(Date)
    case exercise(String)
}
