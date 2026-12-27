import ChalkCore
import SwiftUI

/// Good stand-ins for an exercise, then the whole list. Sections for a `List`.
struct ReplacementSection: View {
    let exerciseID: String
    let equipment: Set<Equipment>
    /// Exercises not to offer, because they are there already.
    let excluded: Set<String>
    let footer: LocalizedStringKey
    let onChoose: (ExerciseDefinition) -> Void

    @Environment(ExerciseLibrary.self) private var library
    @State private var isPicking = false
    @State private var picked: ExerciseDefinition?

    var body: some View {
        let options = library.replacements(for: exerciseID, equipment: equipment, excluding: excluded)
        Section {
            ForEach(options) { exercise in
                Button { onChoose(exercise) } label: {
                    ExerciseRow(exercise: exercise, isFavorite: library.isFavorite(exercise.id))
                }
                .accessibilityIdentifier("Replacement")
            }
            Button("Choose Another…", systemImage: "magnifyingglass") { isPicking = true }
                .sheet(isPresented: $isPicking, onDismiss: choosePicked) {
                    ExercisePicker(allowsMultipleSelection: false) { picked = $0.first }
                }
        } header: {
            Text(options.isEmpty ? "Replacement" : "Good Replacements")
        } footer: {
            Text(footer)
        }
    }

    /// Waits for the picker to be gone, so that closing this screen too is not lost.
    private func choosePicked() {
        guard let picked, picked.id != exerciseID else { return }
        self.picked = nil
        onChoose(picked)
    }
}

/// Picks what takes an exercise's place. Present it as a sheet; it brings its own navigation stack.
struct SwapExerciseSheet: View {
    let exerciseID: String
    let equipment: Set<Equipment>
    let excluded: Set<String>
    let footer: LocalizedStringKey
    /// Called just before the sheet closes.
    let onChoose: (ExerciseDefinition) -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ReplacementSection(
                    exerciseID: exerciseID, equipment: equipment, excluded: excluded, footer: footer
                ) {
                    onChoose($0)
                    dismiss()
                }
            }
            .navigationTitle(library.definition(for: exerciseID)?.name ?? String(localized: "Swap Exercise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
    }
}
