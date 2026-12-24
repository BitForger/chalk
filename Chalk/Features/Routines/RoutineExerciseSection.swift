import ChalkCore
import SwiftUI

/// One exercise in the routine editor, with its options and sets.
struct RoutineExerciseSection: View {
    @Binding var draft: RoutineDraft
    @Binding var exercise: RoutineDraft.Exercise
    let focus: FocusState<RoutineField?>.Binding

    @Environment(ExerciseLibrary.self) private var library
    @State private var isConfirmingRemoval = false
    @State private var isShowingNotes = false

    private var definition: ExerciseDefinition? { library.definition(for: exercise.exerciseID) }
    private var tracking: TrackingStyle { definition?.tracking ?? exercise.fallbackTracking }
    private var name: String { definition?.name ?? exercise.name }
    private var usesReps: Bool { tracking == .weightAndReps || tracking == .bodyweightReps }

    var body: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    if let number = draft.supersetNumber(of: exercise) { RoutineSupersetLabel(number: number) }
                    Text(name)
                        .font(.headline)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    options
                } label: {
                    Label("Options for \(name)", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                        .imageScale(.large)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .confirmationDialog(
                    "Remove \(name)?", isPresented: $isConfirmingRemoval, titleVisibility: .visible
                ) {
                    Button("Remove Exercise", role: .destructive, action: remove)
                }
            }
            if isShowingNotes || !exercise.notes.isEmpty {
                TextField("Exercise Notes", text: $exercise.notes, axis: .vertical)
                    .font(.subheadline)
                    .focused(focus, equals: .exerciseNotes(exercise.id))
            }
            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                RoutineSetRow(
                    set: $exercise[set: set], number: index + 1, tracking: tracking,
                    usesRepRange: exercise.usesRepRange, focus: focus,
                    onDelete: exercise.sets.count == 1 ? nil : { withAnimation { exercise.sets.removeAll { $0.id == set.id } } }
                )
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            .onDelete { exercise.sets.remove(atOffsets: $0) }
            .deleteDisabled(exercise.sets.count == 1)
            Button("Add Set", systemImage: "plus") { withAnimation { exercise.addSet() } }
        }
        // The change rewrites reps, so a field must stop showing what was typed in it.
        .onChange(of: exercise.usesRepRange) { focus.wrappedValue = nil }
    }

    @ViewBuilder private var options: some View {
        if usesReps { Toggle("Rep Range", systemImage: "arrow.left.and.right", isOn: $exercise.usesRepRange) }
        if exercise.notes.isEmpty, !isShowingNotes {
            Button("Add Notes", systemImage: "note.text") { isShowingNotes = true }
        }
        if let next = draft.exercise(after: exercise.id),
           exercise.supersetID == nil || next.supersetID != exercise.supersetID {
            Button("Superset with \(library.definition(for: next.exerciseID)?.name ?? next.name)", systemImage: "link") {
                withAnimation { draft.supersetWithNext(exercise.id) }
            }
        }
        if exercise.supersetID != nil {
            Button("Remove from Superset", systemImage: "minus.circle") {
                withAnimation { draft.removeFromSuperset(exercise.id) }
            }
        }
        Divider()
        Button("Remove Exercise", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
    }

    private func remove() {
        withAnimation { draft.remove(exercise.id) }
    }
}
