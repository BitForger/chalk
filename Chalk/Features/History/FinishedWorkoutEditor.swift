import ChalkCore
import SwiftUI

/// Edits a finished workout. Present it as a sheet; it brings its own navigation stack.
struct FinishedWorkoutEditor: View {
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    private let workout: Workout
    private let latestStart: Date
    private let onSave: () -> Void

    @State private var draft: WorkoutDraft
    @State private var original: WorkoutDraft
    @State private var isPickingExercises = false
    @State private var isConfirmingCancel = false
    @State private var failure = ErrorThenAction()
    @FocusState private var isTyping: Bool

    init(workout: Workout, draft: WorkoutDraft, onSave: @escaping () -> Void) {
        self.workout = workout
        self.onSave = onSave
        latestStart = max(.now, draft.startedAt)
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title)
                        .focused($isTyping)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .focused($isTyping)
                }
                Section {
                    DatePicker("Start", selection: $draft.startedAt, in: ...latestStart)
                    DatePicker("End", selection: $draft.endedAt, in: draft.startedAt...)
                }
                ForEach($draft.exercises) { $exercise in
                    WorkoutEditorExercise(
                        exercise: $exercise, isInSuperset: draft.isInSuperset(exercise), weightUnit: draft.weightUnit,
                        distanceUnit: draft.distanceUnit, isTyping: $isTyping,
                        onAddSet: { draft.addSet(to: exercise.id) },
                        onRemoveSet: { draft.removeSet($0, from: exercise.id) },
                        onRemove: { draft.removeExercise(exercise.id) })
                }
                Section {
                    Button("Add Exercise", systemImage: "plus") { isPickingExercises = true }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onReceive(
                NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification),
                perform: selectNumber)
            .navigationTitle("Edit Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                        .confirmationDialog(
                            "Discard Your Changes?", isPresented: $isConfirmingCancel, titleVisibility: .visible
                        ) {
                            Button("Discard Changes", role: .destructive) { dismiss() }
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isTyping = false }
                }
            }
            .sheet(isPresented: $isPickingExercises) {
                ExercisePicker { draft.add($0) }
            }
            .errorAlert($failure)
        }
        .interactiveDismissDisabled(draft != original)
    }

    /// Selects a number when it is tapped, so typing replaces it.
    private func selectNumber(_ notification: Notification) {
        guard let field = notification.object as? UITextField,
              [.numberPad, .decimalPad].contains(field.keyboardType) else { return }
        field.selectAll(nil)
    }

    private func cancel() {
        if draft == original { dismiss() } else { isConfirmingCancel = true }
    }

    private func save() {
        guard draft != original else { return dismiss() }
        guard !workout.isGone else { return dismiss() }
        failure.attempt {
            try draft.save(to: workout, in: session)
        } then: {
            onSave()
            dismiss()
        }
    }
}
