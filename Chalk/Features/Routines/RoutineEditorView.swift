import ChalkCore
import SwiftData
import SwiftUI

/// Creates or edits a routine. Present it as a sheet; it brings its own navigation stack.
///
/// Everything entered is also kept in `UnsavedRoutineStore` until it is saved or discarded, because iOS may close
/// the app at any time while another one is in front. The editor picks up what is there when it opens.
struct RoutineEditorView: View {
    /// `nil` creates a new routine.
    private let routine: Routine?
    private let source: UnsavedRoutine.Source

    @Environment(AppModel.self) private var app
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    /// State, because a failed save changes the routine and would otherwise change this too.
    @State private var original: RoutineDraft
    @State private var draft: RoutineDraft
    /// Chosen in the picker, but not added yet.
    @State private var pickedIDs: [String] = []
    /// The one exercise that shows its sets. The others are rows, so a long routine stays easy to look over.
    @State private var openID: UUID?
    @State private var hasOpened = false
    @State private var isPicking = false
    @State private var isReordering = false
    @State private var isConfirmingCancel = false
    /// Saved or discarded, so nothing may be kept any more.
    @State private var isDone = false
    @State private var hasFailedToSave = false
    @State private var error: (any Error)?
    @FocusState private var focus: RoutineField?

    init(routine: Routine? = nil) {
        self.init(
            routine: routine, source: routine.map { .routine($0.id) } ?? .new,
            draft: routine.map { RoutineDraft($0) } ?? RoutineDraft())
    }

    /// A new routine that starts out with what was done in a finished workout.
    init(workout: Workout) {
        self.init(routine: nil, source: .workout(workout.id), draft: RoutineDraft(workout))
    }

    /// Continues with an unsaved routine whose original is gone or not at hand. Saving makes a new routine.
    init(unsaved source: UnsavedRoutine.Source) {
        self.init(routine: nil, source: source, draft: RoutineDraft())
    }

    private init(routine: Routine?, source: UnsavedRoutine.Source, draft: RoutineDraft) {
        self.routine = routine
        self.source = source
        _original = State(initialValue: draft)
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Name", text: $draft.name)
                        .font(.title3.bold())
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .focused($focus, equals: .name)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .focused($focus, equals: .notes)
                }
                ForEach(draft.exercises) { exercise in
                    if exercise.id == openID {
                        RoutineExerciseSection(
                            draft: $draft, exercise: $draft[exercise: exercise], focus: $focus)
                    } else {
                        Section {
                            Button { show(exercise.id) } label: {
                                RoutineExerciseSummary(
                                    number: nil, exercise: exercise, supersetNumber: draft.supersetNumber(of: exercise))
                            }
                            .tint(.primary)
                            .accessibilityHint("Shows its sets")
                        }
                    }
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
            .keyboardDoneBar(isShown: focus != nil) { focus = nil }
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
            }
            .sheet(isPresented: $isPicking, onDismiss: { pickedIDs = [] }) {
                ExercisePicker(picked: pickedIDs, onPicksChange: { pickedIDs = $0 }, onPick: add)
            }
            .sheet(isPresented: $isReordering) { RoutineReorderView(draft: $draft) }
            .errorAlert($error)
        }
        .confirmationHost()
        .interactiveDismissDisabled(draft != original || hasFailedToSave)
        .onAppear(perform: open)
        .onChange(of: draft, keep)
        .onChange(of: pickedIDs, keep)
    }

    private func open() {
        guard !hasOpened else { return }
        hasOpened = true
        if let unsaved = app.unsavedRoutines.load(source) {
            draft = unsaved.draft
            pickedIDs = unsaved.pickedIDs.filter { library.definition(for: $0) != nil }
            isPicking = !pickedIDs.isEmpty
        }
        openID = draft.exercises.first?.id
        if routine == nil, draft.name.isEmpty, !isPicking { focus = .name }
    }

    private func show(_ id: UUID) {
        focus = nil
        withAnimation { openID = id }
    }

    private func keep() {
        guard !isDone else { return }
        if draft == original, pickedIDs.isEmpty {
            app.unsavedRoutines.remove(source)
        } else {
            // The draft is still on screen if this fails, and an alert for every letter typed would help nobody.
            try? app.unsavedRoutines.save(UnsavedRoutine(source: source, draft: draft, pickedIDs: pickedIDs))
        }
    }

    private func close() {
        isDone = true
        app.unsavedRoutines.remove(source)
        dismiss()
    }

    private func add(_ exercises: [ExerciseDefinition]) {
        let count = draft.exercises.count
        for exercise in exercises { draft.add(exercise) }
        openID = draft.exercises.dropFirst(count).first?.id ?? openID
        pickedIDs = []
    }

    private func cancel() {
        if draft == original { discard() } else { isConfirmingCancel = true }
    }

    private func save() {
        // A second tap while the sheet closes would create the routine twice.
        guard !isDone else { return }
        do {
            try RoutineStore(context: context).save(draft, to: routine)
            close()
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
        close()
    }
}

#if DEBUG
#Preview("New Routine", traits: .sampleData) {
    RoutineEditorView()
}
#endif
