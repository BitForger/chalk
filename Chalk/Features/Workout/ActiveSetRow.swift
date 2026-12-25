import ChalkCore
import SwiftUI

/// One set: its type, the earlier performance, the numbers and the tick.
struct ActiveSetRow: View {
    let set: WorkoutSet
    let exercise: WorkoutExercise
    let index: Int
    let number: Int
    let isGrouped: Bool
    let definition: ExerciseDefinition
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding
    let onShowPlates: (PlateCalculatorTarget) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var fieldWidth = SetRowMetrics.field
    @Environment(\.confirm) private var confirm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let previous = editor.previousSet(for: set, in: exercise)
        let format = editor.format
        VStack(alignment: .leading, spacing: 4) {
            if typeSize.isAccessibilitySize {
                HStack {
                    menu
                    previousButton(previous, format)
                    checkButton
                }
                ForEach(SetEntryValue.shown(for: definition.tracking), id: \.self) { value in
                    HStack {
                        Text(format.title(for: value, style: definition.tracking))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityHidden(true)
                        field(value, previous, format)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                HStack(spacing: SetRowMetrics.spacing) {
                    menu
                    previousButton(previous, format)
                    ForEach(SetEntryValue.shown(for: definition.tracking), id: \.self) { value in
                        field(value, previous, format).frame(width: fieldWidth)
                    }
                    checkButton
                }
            }
            SetRowDetails(set: set, records: editor.records[set.id] ?? [])
        }
        .id(set.id)
        .listRowBackground(SupersetRowBackground(isGrouped: isGrouped, isCompleted: set.isCompleted))
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", action: requestDeletion).tint(.red)
        }
    }

    private var menu: some View {
        SetOptionsMenu(
            set: self.set, position: index + 1, number: number, usesPlates: definition.plateLoading != nil,
            editor: editor, onShowPlates: showPlates, onDelete: requestDeletion)
    }

    private func previousButton(_ previous: LoggedSetValues?, _ format: SetEntryFormat) -> some View {
        PreviousSetButton(
            summary: previous.flatMap { format.summary(of: $0, style: definition.tracking) }, canCopy: !set.isCompleted
        ) {
            if let previous { editor.copyPrevious(previous, to: set, style: definition.tracking) }
        }
    }

    private func field(_ value: SetEntryValue, _ previous: LoggedSetValues?, _ format: SetEntryFormat) -> some View {
        SetEntryField(
            value: value, set: set, suggestion: editor.suggestion(for: value, in: set, previous: previous),
            accessibilityName: String(
                localized: "Set \(index + 1), \(format.accessibilityName(for: value, style: definition.tracking))"),
            editor: editor, focus: focus)
    }

    private var checkButton: some View {
        Button(action: toggle) {
            Image(systemName: set.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(set.isCompleted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: SetRowMetrics.check, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Set \(index + 1) complete")
        .accessibilityAddTraits(set.isCompleted ? .isSelected : [])
    }

    private func toggle() {
        // The closure runs at once, so the set is saved before the first frame is drawn.
        focus.wrappedValue = withAnimation(reduceMotion ? nil : Motion.row) { editor.toggle(set, in: exercise) }
    }

    private func showPlates() {
        guard let style = definition.plateLoading else { return }
        editor.flush()
        let kilograms = set.weightKilograms ?? editor.suggestion(for: .weight, in: set) ?? 0
        onShowPlates(PlateCalculatorTarget(kilograms: kilograms, style: style, exerciseID: definition.id))
    }

    private func requestDeletion() {
        guard editor.hasContent(set) else { return editor.remove(set) }
        confirm(Text("Delete this set?"), message: Text("Its numbers will be lost."), button: "Delete Set") {
            editor.remove(set)
        }
    }
}
