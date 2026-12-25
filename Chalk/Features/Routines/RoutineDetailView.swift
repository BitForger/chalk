import ChalkCore
import SwiftUI

/// Everything in a routine, with Start and Edit. Present it as a sheet; it brings its own navigation stack.
struct RoutineDetailView: View {
    let routine: Routine
    /// Called just before the sheet closes. Start the workout after it has closed.
    let onStart: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ExerciseLibrary.self) private var library
    @State private var isEditing = false
    @State private var isShowingMuscles = false

    var body: some View {
        // Reads through a draft so the preview and the editor always agree.
        let draft = RoutineDraft(routine)
        let muscles = MuscleLoadSummary(draft) { library.definition(for: $0) }
        NavigationStack {
            List {
                if !draft.notes.isEmpty {
                    Section("Notes") { Text(draft.notes) }
                }
                if !draft.exercises.isEmpty {
                    Section {
                        MuscleSummaryCard(
                            summary: muscles, showsProgress: false,
                            lastLine: muscles.plannedSets == 0
                                ? nil : Text(SetCount.sets(Double(muscles.plannedSets)))
                        ) { isShowingMuscles = true }
                    }
                }
                Section("Exercises") {
                    ForEach(draft.exercises) { exercise in
                        RoutineExerciseSummary(
                            exercise: exercise, supersetNumber: draft.supersetNumber(of: exercise))
                    }
                }
            }
            .navigationTitle(draft.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { isEditing = true }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: start) {
                    Text("Start Workout")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
        }
        .sheet(isPresented: $isEditing) { RoutineEditorView(routine: routine) }
        .sheet(isPresented: $isShowingMuscles) { MuscleSheet(summary: muscles, showsProgress: false) }
    }

    private func start() {
        onStart()
        dismiss()
    }
}
