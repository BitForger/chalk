import ChalkCore
import SwiftUI

/// Opens the editor with a finished workout's exercises and results as targets. Nothing is stored until the user saves.
///
/// Inside a `Menu` a button cannot present a sheet. There, present `RoutineEditorView(workout:)` from outside the menu.
struct SaveAsRoutineButton: View {
    let workout: Workout
    @State private var isEditing = false

    var body: some View {
        Button("Save as Routine", systemImage: "square.and.arrow.down") { isEditing = true }
            .sheet(isPresented: $isEditing) { RoutineEditorView(workout: workout) }
    }
}
