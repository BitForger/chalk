import ChalkCore
import SwiftUI

/// One exercise in the workout editor: its sets, "Add Set" and "Remove".
struct WorkoutEditorExercise: View {
    @Binding var exercise: WorkoutDraft.Exercise
    let isInSuperset: Bool
    let weightUnit: WeightUnit
    let distanceUnit: DistanceUnit
    let isTyping: FocusState<Bool>.Binding
    let onAddSet: () -> Void
    let onRemoveSet: (SetDraft.ID) -> Void
    let onRemove: () -> Void
    @State private var isConfirmingRemoval = false

    var body: some View {
        Section {
            HStack {
                VStack(alignment: .leading) {
                    Text(exercise.name)
                        .font(.headline)
                    if isInSuperset {
                        Text("Superset")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Remove \(exercise.name)", systemImage: "trash", role: .destructive) {
                    isConfirmingRemoval = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
                .confirmationDialog(
                    "Remove \(exercise.name)?", isPresented: $isConfirmingRemoval, titleVisibility: .visible
                ) {
                    Button("Remove Exercise", role: .destructive, action: onRemove)
                }
            }
            ForEach($exercise.sets) { $set in
                WorkoutEditorSetRow(
                    set: $set, name: label(for: set), style: exercise.style, weightUnit: weightUnit,
                    distanceUnit: distanceUnit, isTyping: isTyping, onRemove: { remove(set.id) })
            }
            Button("Add Set", systemImage: "plus", action: onAddSet)
        }
    }

    /// The last set takes its exercise with it, so that asks first.
    private func remove(_ set: SetDraft.ID) {
        if exercise.sets.count == 1 { isConfirmingRemoval = true } else { onRemoveSet(set) }
    }

    private func label(for set: SetDraft) -> String {
        guard set.kind != .warmUp else { return set.kind.name }
        let number = exercise.sets.prefix { $0.id != set.id }.count { $0.kind != .warmUp } + 1
        return String(localized: "Set \(number)")
    }
}
