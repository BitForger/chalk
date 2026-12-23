import ChalkCore
import SwiftUI

/// Chooses one or more exercises. Present it as a sheet; it brings its own navigation stack.
struct ExercisePicker: View {
    /// Called with the chosen exercises, in the order they were picked, just before the picker closes.
    let onPick: ([ExerciseDefinition]) -> Void

    var body: some View {
        ContentUnavailableView("Coming Soon", systemImage: "hammer")
    }
}
