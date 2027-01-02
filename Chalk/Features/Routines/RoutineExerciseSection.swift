import ChalkCore
import SwiftUI

/// The open exercise in the routine editor, with its options and sets.
struct RoutineExerciseSection: View {
    @Binding var draft: RoutineDraft
    @Binding var exercise: RoutineDraft.Exercise
    let focus: FocusState<RoutineField?>.Binding
    let onRepRange: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.confirm) private var confirm
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isShowingNotes = false

    private var definition: ExerciseDefinition? { library.definition(for: exercise.exerciseID) }
    private var tracking: TrackingStyle { definition?.tracking ?? exercise.fallbackTracking }
    private var name: String { definition?.name ?? exercise.name }
    private var hasRepRange: Bool {
        (tracking == .weightAndReps || tracking == .bodyweightReps)
            && exercise.sets.contains { $0.kind == .working || $0.kind == .failure }
    }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize { ExerciseTile(exerciseID: exercise.exerciseID) }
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
                    Label("Options for \(name)", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                        .imageScale(.large)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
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
                    focus: focus, onReps: { exercise.start(set.id, withReps: $0) },
                    onDelete: exercise.sets.count == 1 ? nil : { withAnimation { exercise.sets.removeAll { $0.id == set.id } } }
                )
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            .onDelete { exercise.sets.remove(atOffsets: $0) }
            .deleteDisabled(exercise.sets.count == 1)
            ViewThatFits(in: .horizontal) {
                HStack {
                    addSet
                    Spacer()
                    superset
                }
                VStack(alignment: .leading, spacing: 16) {
                    addSet
                    superset
                }
            }
            // Otherwise a tap anywhere in the row would press both.
            .buttonStyle(.borderless)
        }
    }

    private var addSet: some View {
        Button("Add Set", systemImage: "plus") { withAnimation { exercise.addSet() } }
    }

    @ViewBuilder private var superset: some View {
        if let next = draft.exercise(after: exercise.id),
           exercise.supersetID == nil || next.supersetID != exercise.supersetID {
            Button("Superset", systemImage: "link") { withAnimation { draft.supersetWithNext(exercise.id) } }
                .accessibilityLabel("Superset with \(library.definition(for: next.exerciseID)?.name ?? next.name)")
        }
    }

    @ViewBuilder private var options: some View {
        if hasRepRange {
            Button(action: onRepRange) {
                Text("Rep Range")
                if let range = exercise.repRange.ordered { Text(RoutineTargetText.reps(range)) }
                Image(systemName: "arrow.left.and.right")
            }
        }
        if exercise.notes.isEmpty, !isShowingNotes {
            Button("Add Notes", systemImage: "note.text") { isShowingNotes = true }
        }
        if exercise.supersetID != nil {
            Button("Remove from Superset", systemImage: "minus.circle") {
                withAnimation { draft.removeFromSuperset(exercise.id) }
            }
        }
        Divider()
        Button("Remove Exercise", systemImage: "trash", role: .destructive) {
            confirm(Text("Remove \(name)?"), button: "Remove Exercise", action: remove)
        }
    }

    private func remove() {
        withAnimation { draft.remove(exercise.id) }
    }
}
