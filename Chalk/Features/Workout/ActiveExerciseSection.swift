import ChalkCore
import SwiftUI

/// One exercise of the live workout with all its sets.
struct ActiveExerciseSection: View {
    let exercise: WorkoutExercise
    let superset: WorkoutSupersets.Position?
    let canJoinNext: Bool
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding
    let onShowDetails: () -> Void
    let onReorder: () -> Void
    let onShowPlates: (PlateCalculatorTarget) -> Void
    let onAvoid: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAddingNote = false

    var body: some View {
        let definition = library.definition(for: exercise)
        let sets = exercise.orderedSets
        Section {
            VStack(alignment: .leading) {
                ActiveExerciseHeader(
                    exercise: exercise, definition: definition, superset: superset, canJoinNext: canJoinNext,
                    editor: editor, onShowDetails: onShowDetails, onReorder: onReorder, onAddNote: addNote,
                    onAvoid: onAvoid)
                if let suggestion = editor.readings[exercise.id]?.suggestion {
                    Text(suggestion.message(unit: editor.format.weightUnit))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if isAddingNote || !exercise.notes.isEmpty {
                    WorkoutTextField(
                        prompt: "Exercise Notes", field: .exerciseNotes(exercise.id), stored: exercise.notes,
                        editor: editor, focus: focus)
                        .font(.subheadline)
                }
                if let style = definition.plateLoading {
                    PlateRow(
                        exercise: exercise, exerciseID: definition.id, style: style, editor: editor,
                        onShowPlates: onShowPlates)
                }
                SetColumnTitles(style: definition.tracking, format: editor.format)
            }
            .listRowSeparator(.hidden)
            ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                ActiveSetRow(
                    set: set, exercise: exercise, index: index, number: number(of: index, in: sets),
                    isGrouped: superset != nil,
                    definition: definition, editor: editor, focus: focus, onShowPlates: onShowPlates)
            }
            .listRowSeparator(.hidden)
            if editor.asksIfSteady(exercise) {
                SteadyQuestion(answer: editor.steady[exercise.id]) { editor.setSteady($0, for: exercise) }
                    .listRowSeparator(.hidden)
            }
            // Only additions are animated: animating a deletion draws the deleted model again.
            Button("Add Set", systemImage: "plus") {
                withAnimation(reduceMotion ? nil : Motion.row) { editor.addSet(to: exercise) }
            }
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 8))
        .listRowBackground(SupersetRowBackground(isGrouped: superset != nil))
    }

    /// Warm-ups are not counted, so the first working set is always 1.
    private func number(of index: Int, in sets: [WorkoutSet]) -> Int {
        sets[...index].count { $0.kind != .warmUp }
    }

    private func addNote() {
        isAddingNote = true
        // The field has to be on screen before it can take focus.
        Task { focus.wrappedValue = .exerciseNotes(exercise.id) }
    }
}
