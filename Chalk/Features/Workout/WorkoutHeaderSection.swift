import SwiftUI

/// The workout's title and notes, both editable.
struct WorkoutHeaderSection: View {
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding

    var body: some View {
        Section {
            WorkoutTextField(
                prompt: "Workout Title", field: .title, stored: editor.workout.title, editor: editor, focus: focus)
                .font(.title2.bold())
            WorkoutTextField(
                prompt: "Notes", field: .notes, stored: editor.workout.notes, editor: editor, focus: focus)
        }
    }
}
