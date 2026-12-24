import ChalkCore
import SwiftUI

/// The exercise's name, its place in a superset and its menu.
struct ActiveExerciseHeader: View {
    let exercise: WorkoutExercise
    let definition: ExerciseDefinition
    let superset: WorkoutSupersets.Position?
    let canJoinNext: Bool
    let editor: WorkoutEditor
    let onReorder: () -> Void
    let onAddNote: () -> Void

    @State private var isShowingDetails = false
    @State private var isConfirmingRemoval = false

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                if let superset {
                    Text("\(Image(systemName: "link")) Superset \(superset.group + 1) · \(superset.index + 1) of \(superset.count)")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Superset \(superset.group + 1), \(superset.index + 1) of \(superset.count)")
                }
                Button(definition.name) { isShowingDetails = true }
                    .buttonStyle(.borderless)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHint("Shows exercise details")
            }
            Spacer()
            Menu {
                RestTimePicker(exercise: exercise, editor: editor)
                if exercise.notes.isEmpty {
                    Button("Add Note", systemImage: "note.text", action: onAddNote)
                }
                Section {
                    if canJoinNext {
                        Button("Superset with Next", systemImage: "link") { editor.joinWithNext(exercise) }
                    }
                    if superset != nil {
                        Button("Remove from Superset", systemImage: "minus.circle") { editor.leaveSuperset(exercise) }
                    }
                    Button("Reorder Exercises", systemImage: "arrow.up.arrow.down", action: onReorder)
                }
                Button("Remove Exercise", systemImage: "trash", role: .destructive, action: requestRemoval)
            } label: {
                Label("Options for \(definition.name)", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .confirmationDialog("Remove \(definition.name)?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
                Button("Remove Exercise", role: .destructive) { editor.remove(exercise) }
            } message: {
                Text("Its completed sets will be deleted.")
            }
        }
        .navigationDestination(isPresented: $isShowingDetails) { ExerciseDetailView(exerciseID: exercise.exerciseID) }
    }

    private func requestRemoval() {
        if exercise.orderedSets.contains(where: \.isCompleted) {
            isConfirmingRemoval = true
        } else {
            editor.remove(exercise)
        }
    }
}
