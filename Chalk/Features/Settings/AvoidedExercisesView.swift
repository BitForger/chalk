import ChalkCore
import SwiftUI

/// Exercises Chalk has been told not to suggest, to allow again.
struct AvoidedExercisesView: View {
    @Environment(ExerciseLibrary.self) private var library
    @State private var error: (any Error)?

    var body: some View {
        let avoided = library.all.filter { library.isAvoided($0.id) }
        List {
            if !avoided.isEmpty {
                Section {
                    ForEach(avoided) { exercise in
                        row(exercise)
                    }
                } footer: {
                    Text("Allowing an exercise again does not put it back into your plans.")
                }
            }
        }
        .overlay {
            if avoided.isEmpty {
                ContentUnavailableView("No Avoided Exercises", systemImage: "hand.raised")
            }
        }
        .navigationTitle("Avoided Exercises")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
    }

    /// The button moves below a name that leaves no room beside it.
    private func row(_ exercise: ExerciseDefinition) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(exercise.name).lineLimit(1)
                Spacer()
                allowButton(exercise)
            }
            VStack(alignment: .leading) {
                Text(exercise.name)
                allowButton(exercise)
            }
        }
    }

    private func allowButton(_ exercise: ExerciseDefinition) -> some View {
        Button("Allow") {
            do { try withAnimation { try library.setAvoided(false, for: exercise.id) } } catch { self.error = error }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Allow \(exercise.name)")
    }
}
