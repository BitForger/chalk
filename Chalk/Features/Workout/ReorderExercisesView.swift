import ChalkCore
import SwiftUI

/// A short list for dragging exercises into order.
struct ReorderExercisesView: View {
    let editor: WorkoutEditor

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let exercises = editor.workout.orderedExercises
        let supersets = WorkoutSupersets.positions(exercises)
        NavigationStack {
            List {
                ForEach(exercises) { exercise in
                    VStack(alignment: .leading) {
                        Text(library.definition(for: exercise).name)
                        if let superset = supersets[exercise.id] {
                            Label("Superset \(superset.group + 1)", systemImage: "link")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove(perform: editor.moveExercises)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .errorAlert(Bindable(editor).error)
    }
}
