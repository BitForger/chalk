import ChalkCore
import SwiftData
import SwiftUI

/// Creates or edits a routine. Present it as a sheet; it brings its own navigation stack.
struct RoutineEditorView: View {
    /// `nil` creates a new routine.
    private let routine: Routine?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    /// State, because a failed save changes the routine and would otherwise change this too.
    @State private var original: RoutineDraft
    @State private var draft: RoutineDraft
    @State private var isPicking = false
    @State private var isReordering = false
    @State private var isConfirmingCancel = false
    @State private var isSaved = false
    @State private var hasFailedToSave = false
    @State private var error: (any Error)?
    @FocusState private var focus: RoutineField?

    init(routine: Routine? = nil) {
        self.init(routine: routine, draft: routine.map { RoutineDraft($0) } ?? RoutineDraft())
    }

    /// A new routine that starts out with what was done in a finished workout.
    init(workout: Workout) {
        self.init(routine: nil, draft: RoutineDraft(workout))
    }

    private init(routine: Routine?, draft: RoutineDraft) {
        self.routine = routine
        _original = State(initialValue: draft)
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Name", text: $draft.name)
                        .font(.headline)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .focused($focus, equals: .name)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .focused($focus, equals: .notes)
                }
                ForEach(draft.exercises) { exercise in
                    RoutineExerciseSection(
                        draft: $draft, exercise: $draft[exercise: exercise], focus: $focus)
                }
                Section {
                    Button("Add Exercises", systemImage: "plus") { isPicking = true }
                    if draft.exercises.count > 1 {
                        Button("Reorder Exercises", systemImage: "arrow.up.arrow.down") { isReordering = true }
                    }
                } footer: {
                    if !draft.canSave { Text("A routine needs a name and at least one exercise.") }
                }
            }
            .listSectionSpacing(.compact)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(routine == nil ? "New Routine" : "Edit Routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                        .confirmationDialog(
                            "Discard your changes?", isPresented: $isConfirmingCancel, titleVisibility: .visible
                        ) {
                            Button("Discard Changes", role: .destructive, action: discard)
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!draft.canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .sheet(isPresented: $isPicking) { RoutineExercisePicker(onPick: add) }
            .sheet(isPresented: $isReordering) { RoutineReorderView(draft: $draft) }
            .errorAlert($error)
        }
        .interactiveDismissDisabled(draft != original || hasFailedToSave)
        .onAppear {
            if routine == nil, draft.name.isEmpty { focus = .name }
        }
    }

    private func add(_ exercises: [ExerciseDefinition]) {
        for exercise in exercises { draft.add(exercise) }
    }

    private func cancel() {
        if draft == original { discard() } else { isConfirmingCancel = true }
    }

    private func save() {
        // A second tap while the sheet closes would create the routine twice.
        guard !isSaved else { return }
        do {
            try RoutineStore(context: context).save(draft, to: routine)
            isSaved = true
            dismiss()
        } catch {
            // Stays open with the draft, so the user can try again.
            hasFailedToSave = true
            self.error = routine == nil && error is SaveError ? RoutineNotCreatedError() : error
        }
    }

    /// After a failed save the edited values are still in memory and would be saved later, so the old ones go back.
    private func discard() {
        if hasFailedToSave, let routine {
            do {
                try RoutineStore(context: context).save(original, to: routine)
            } catch is SaveError {
                // The user has already been told. The old values are in memory and the next save stores them.
            } catch {
                self.error = error
                return
            }
        }
        dismiss()
    }
}

#if DEBUG
#Preview("New Routine", traits: .sampleData) {
    RoutineEditorView()
}
#endif
