import ChalkCore
import SwiftData

extension Workout {
    /// Whether the workout has been deleted, saved or not. Nothing else may be read from it then.
    var isGone: Bool { isDeleted || modelContext == nil }
}
