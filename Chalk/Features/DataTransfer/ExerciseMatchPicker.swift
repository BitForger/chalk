import ChalkCore
import SwiftUI

/// Picks the Chalk exercise that an imported one becomes.
struct ExerciseMatchPicker: View {
    let exercise: ImportedExercise
    let choice: ExerciseChoice
    let onPick: (ExerciseChoice) -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        List {
            if query.isEmpty {
                Section {
                    row("Create “\(exercise.name)”", .new)
                } footer: {
                    Text("Adds it as a custom exercise.")
                }
            }
            Section {
                ForEach(results) { row($0.name, .existing($0)) }
            } header: {
                Text("Use an Existing Exercise")
            } footer: {
                Text("Only exercises that record the same kind of numbers are listed.")
            }
        }
        .overlay {
            if results.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Exercises")
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var results: [ExerciseDefinition] {
        library.search(query).filter { exercise.fits($0) }
    }

    private func row(_ title: String, _ option: ExerciseChoice) -> some View {
        Button {
            onPick(option)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).foregroundStyle(Color.primary)
                    if case .existing(let match) = option, let alsoCalled = match.alsoCalled {
                        Text(alsoCalled)
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer()
                if option == choice { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .accessibilityAddTraits(option == choice ? .isSelected : [])
    }
}
