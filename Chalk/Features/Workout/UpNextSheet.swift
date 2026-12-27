import ChalkCore
import SwiftUI

/// The whole workout as a list: the exercise being done, what is up next and what is done. Also the place for the
/// workout's title and notes.
struct UpNextSheet: View {
    let editor: WorkoutEditor
    let adjust: AdjustToday
    /// Runs once the sheet has closed.
    let onDiscard: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(RestTimer.self) private var restTimer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.confirm) private var confirm
    @FocusState private var focus: WorkoutEntryField?
    @State private var editMode = EditMode.inactive
    @State private var isAddingExercises = false
    @State private var isShowingMuscles = false

    var body: some View {
        let exercises = editor.workout.orderedExercises
        let current = editor.currentSet?.exercise
        let done = exercises.filter { $0 !== current && !$0.orderedSets.isEmpty && $0.orderedSets.allSatisfy(\.isCompleted) }
        let upNext = exercises.filter { exercise in exercise !== current && !done.contains { $0 === exercise } }
        let supersets = WorkoutSupersets.positions(exercises)
        NavigationStack {
            List {
                if let current {
                    Section {
                        row(current, supersets, detail: position(of: current, in: exercises), tile: .stage)
                        ForEach(current.orderedSets) { set in
                            UpNextSetRow(set: set, exercise: current, editor: editor, onOpen: { open(set) })
                        }
                        .onDelete { offsets in offsets.map { current.orderedSets[$0] }.forEach(requestDeletion) }
                        Button("Add Set", systemImage: "plus") { editor.addSet(to: current) }
                    }
                }
                Section("Up Next") {
                    ForEach(upNext) { exercise in
                        row(exercise, supersets, detail: planned(exercise))
                            .swipeActions(allowsFullSwipe: false) {
                                Button("Remove", systemImage: "trash") { requestRemoval(exercise) }.tint(.red)
                            }
                    }
                    .onMove { offsets, destination in
                        var ids = upNext.map(\.id)
                        ids.move(fromOffsets: offsets, toOffset: destination)
                        editor.reorder(ids)
                    }
                    .onDelete { offsets in offsets.map { upNext[$0] }.forEach(requestRemoval) }
                    Button("Add Exercises", systemImage: "plus") { isAddingExercises = true }
                }
                if !done.isEmpty {
                    Section("Done") {
                        ForEach(done) { exercise in
                            row(exercise, supersets, detail: logged(exercise), isDone: true)
                                .swipeActions(allowsFullSwipe: false) {
                                    Button("Remove", systemImage: "trash") { requestRemoval(exercise) }.tint(.red)
                                }
                        }
                    }
                }
                if !exercises.isEmpty {
                    WorkoutMusclesSection(workout: editor.workout, onShow: { isShowingMuscles = true })
                }
                if editor.isFromPlan || editor.adjustment != nil {
                    Section { AdjustTodayCard(adjust: adjust) }
                }
                Section("Workout") {
                    WorkoutTextField(
                        prompt: "Workout Title", field: .title, stored: editor.workout.title, editor: editor,
                        focus: $focus)
                    WorkoutTextField(
                        prompt: "Notes", field: .notes, stored: editor.workout.notes, editor: editor, focus: $focus)
                }
                Section {
                    Button("Discard Workout", role: .destructive, action: onDiscard)
                }
            }
            .environment(\.editMode, $editMode)
            .scrollDismissesKeyboard(.interactively)
            .bottomBar {
                if focus == nil, restTimer.interval != nil {
                    RestTimerBar()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: 600)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(editor.workout.title.isEmpty ? String(localized: "Workout") : editor.workout.title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarStays()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "chevron.down") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(editMode.isEditing ? "Done" : "Edit") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .disabled(exercises.isEmpty)
                }
            }
            .sheet(isPresented: $isAddingExercises) { ExercisePicker(onPick: editor.add) }
            .sheet(isPresented: $isShowingMuscles) { WorkoutMusclesSheet(workout: editor.workout) }
        }
        .onChange(of: focus) { editor.focusChanged(to: focus) }
        .onDisappear { editor.focusChanged(to: nil) }
        .errorAlert(Bindable(editor).error)
    }

    // MARK: Rows

    private func row(
        _ exercise: WorkoutExercise, _ supersets: [UUID: WorkoutSupersets.Position], detail: String,
        isDone: Bool = false, tile: CoverStyle = .plain
    ) -> some View {
        Button { open(exercise) } label: {
            HStack(spacing: 12) {
                ExerciseTile(exerciseID: exercise.exerciseID, style: tile, size: 48)
                VStack(alignment: .leading, spacing: 1) {
                    Text(library.definition(for: exercise).name).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    if let superset = supersets[exercise.id] {
                        Label("Superset \(superset.group + 1)", systemImage: "link")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Done")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows this exercise")
    }

    private func position(of exercise: WorkoutExercise, in exercises: [WorkoutExercise]) -> String {
        String(localized: "Now, exercise \((exercises.firstIndex { $0 === exercise } ?? 0) + 1) of \(exercises.count)")
    }

    /// `3 sets, 135 lb × 5`
    private func planned(_ exercise: WorkoutExercise) -> String {
        let sets = exercise.orderedSets
        let count = String(AttributedString(localized: "^[\(sets.count) set](inflect: true)").characters)
        let style = library.definition(for: exercise).tracking
        guard let set = sets.first(where: { !$0.isCompleted && $0.kind != .warmUp }) ?? sets.first,
              let text = editor.format.text(editor.values(of: set), style: style) else { return count }
        return "\(count), \(text)"
    }

    /// `225 × 5, 225 × 5, 225 × 4`
    private func logged(_ exercise: WorkoutExercise) -> String {
        let style = library.definition(for: exercise).tracking
        return exercise.orderedSets
            .compactMap { editor.format.summary(of: editor.values(of: $0), style: style) }
            .joined(separator: ", ")
    }

    // MARK: Actions

    private func open(_ set: WorkoutSet) {
        editor.show(set)
        dismiss()
    }

    private func open(_ exercise: WorkoutExercise) {
        guard !exercise.orderedSets.isEmpty else { return editor.addSet(to: exercise) }
        editor.show(exercise)
        dismiss()
    }

    private func requestDeletion(_ set: WorkoutSet) {
        guard editor.hasContent(set) else { return editor.remove(set) }
        confirm(Text("Delete this set?"), message: Text("Its numbers will be lost."), button: "Delete Set") {
            editor.remove(set)
        }
    }

    private func requestRemoval(_ exercise: WorkoutExercise) {
        ExerciseRemoval(editor: editor, confirm: confirm).request(exercise, library.definition(for: exercise).name)
    }
}

/// A set of the exercise being done. The row opens it, and its tick works here too.
private struct UpNextSetRow: View {
    let set: WorkoutSet
    let exercise: WorkoutExercise
    let editor: WorkoutEditor
    let onOpen: () -> Void

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        let name = SetText.name(of: set, in: exercise)
        let text = editor.format.text(editor.values(of: set), style: library.definition(for: exercise).tracking)
        HStack {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Text(name).font(.subheadline).foregroundStyle(.secondary)
                    Text(text ?? "–")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(set.isCompleted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .accessibilityHint("Shows this set")
            Button { if editor.toggle(set, in: exercise) != nil { onOpen() } } label: {
                Image(systemName: set.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isCompleted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("\(name) complete")
            .accessibilityAddTraits(set.isCompleted ? .isSelected : [])
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 8))
    }
}
