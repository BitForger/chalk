import Foundation

/// Pages Home can push. Everything is passed by ID, since it may be deleted while its page is on the stack.
enum HomeRoute: Hashable {
    case routine(UUID)
    case plan(UUID)
    /// A finished workout.
    case workout(UUID)
    case exercise(String)
}
