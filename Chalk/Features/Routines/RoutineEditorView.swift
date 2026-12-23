import ChalkCore
import SwiftUI

/// Creates or edits a routine. Present it as a sheet; it brings its own navigation stack.
struct RoutineEditorView: View {
    /// `nil` creates a new routine.
    var routine: Routine?

    var body: some View {
        ContentUnavailableView("Coming Soon", systemImage: "hammer")
    }
}
