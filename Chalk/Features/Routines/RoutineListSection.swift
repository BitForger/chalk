import ChalkCore
import SwiftUI

/// The user's routines as a `Section`, for the list on the Workout tab.
struct RoutineListSection: View {
    /// Called when the user starts a routine.
    let onStart: (Routine) -> Void

    var body: some View {
        ContentUnavailableView("Coming Soon", systemImage: "hammer")
    }
}
