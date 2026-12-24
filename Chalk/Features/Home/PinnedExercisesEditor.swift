import ChalkCore
import SwiftUI

/// Adds, reorders and removes the exercises charted on Home. Changes apply at once.
struct PinnedExercisesEditor: View {
    let overview: TrainingOverview

    @Environment(AppSettings.self) private var settings
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isPicking = false

    var body: some View {
        let suggestions = overview.mostTrained(5, excluding: settings.pinnedExerciseIDs)
        NavigationStack {
            List {
                Section("Pinned") {
                    ForEach(settings.pinnedExerciseIDs, id: \.self) { id in
                        Text(library.definition(for: id).name(orLogged: overview.exercises[id]?.loggedName))
                    }
                    .onMove(perform: move)
                    .onDelete(perform: remove)
                    Button("Choose Exercises", systemImage: "plus", action: pick)
                }
                if !suggestions.isEmpty {
                    Section("Most Trained") {
                        ForEach(suggestions, id: \.exerciseID) { history in
                            let name = library.definition(for: history.exerciseID).name(orLogged: history.loggedName)
                            Button { pin([history.exerciseID]) } label: {
                                HStack {
                                    Text(name).foregroundStyle(Color.primary)
                                    Spacer()
                                    Image(systemName: "pin").accessibilityHidden(true)
                                }
                            }
                            .accessibilityLabel("Pin \(name)")
                        }
                    }
                }
            }
            .navigationTitle("Pinned Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !settings.pinnedExerciseIDs.isEmpty {
                    ToolbarItem(placement: .primaryAction) { EditButton() }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .sheet(isPresented: $isPicking) {
                ExercisePicker { picked in pin(picked.map(\.id)) }
            }
        }
    }

    private func pick() { isPicking = true }

    private func pin(_ ids: [String]) {
        var pinned = settings.pinnedExerciseIDs
        for id in ids where !pinned.contains(id) { pinned.append(id) }
        withAnimation { settings.pinnedExerciseIDs = pinned }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        settings.pinnedExerciseIDs.move(fromOffsets: offsets, toOffset: destination)
    }

    private func remove(at offsets: IndexSet) {
        settings.pinnedExerciseIDs.remove(atOffsets: offsets)
    }
}
