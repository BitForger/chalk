import ChalkCore
import SwiftUI

/// Exercises the user removed from the list, with a way to bring them back.
struct HiddenExercisesView: View {
    @Environment(ExerciseLibrary.self) private var library
    @State private var error: (any Error)?

    var body: some View {
        let hidden = library.all.filter { library.isHidden($0.id) }
        List(hidden) { exercise in
            HStack {
                NavigationLink(value: ExerciseRoute.detail(exercise.id)) {
                    ExerciseRow(exercise: exercise, isFavorite: library.isFavorite(exercise.id))
                }
                Button("Unhide") { unhide(exercise) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Unhide \(exercise.name)")
            }
        }
        .overlay {
            if hidden.isEmpty {
                ContentUnavailableView(
                    "No Hidden Exercises", systemImage: "eye",
                    description: Text("Exercises you hide are kept here so you can bring them back."))
            }
        }
        .navigationTitle("Hidden Exercises")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
    }

    private func unhide(_ exercise: ExerciseDefinition) {
        do { try withAnimation { try library.setHidden(false, for: exercise.id) } } catch { self.error = error }
    }
}
