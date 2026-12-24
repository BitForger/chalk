import Foundation

/// Screens Home can push. Workouts are passed by ID, since one may be deleted while it is on the stack.
enum HomeRoute: Hashable {
    case workout(UUID)
    /// A day with several workouts. They are listed by ID, as days shift when the time zone changes.
    case day(Date, [UUID])
    case exercise(String)
}
