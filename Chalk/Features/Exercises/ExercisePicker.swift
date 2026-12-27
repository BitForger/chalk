import ChalkCore
import SwiftUI

/// Chooses one or more exercises. Present it as a sheet; it brings its own navigation stack.
struct ExercisePicker: View {
    /// Picks the first exercise tapped and closes, for example to replace an exercise.
    private let allowsMultipleSelection: Bool
    private let onPicksChange: ([String]) -> Void
    /// Called with the chosen exercises, in the order they were picked, just before the picker closes.
    private let onPick: ([ExerciseDefinition]) -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter = ExerciseFilter()
    @State private var picks: ExercisePickOrder
    @State private var newExercise: ExerciseDraft?
    @State private var createdID: String?
    @State private var hasPicked = false

    /// - Parameters:
    ///   - picked: IDs of exercises that start out chosen.
    ///   - onPicksChange: Called with the IDs on every choice, for a caller that keeps them.
    init(
        allowsMultipleSelection: Bool = true, picked: [String] = [], onPicksChange: @escaping ([String]) -> Void = { _ in },
        onPick: @escaping ([ExerciseDefinition]) -> Void
    ) {
        self.allowsMultipleSelection = allowsMultipleSelection
        self.onPicksChange = onPicksChange
        self.onPick = onPick
        _picks = State(initialValue: ExercisePickOrder(picked))
    }

    var body: some View {
        NavigationStack {
            ExerciseList(filter: $filter, allowsHiding: false) { name in
                newExercise = ExerciseDraft(name: name)
            } row: { exercise in
                ExercisePickRow(
                    exercise: exercise, showsPosition: allowsMultipleSelection, picks: picks
                ) { choose(exercise.id) }
            }
            .bottomBar {
                if allowsMultipleSelection { ExercisePickBar(picks: picks, onChange: onPicksChange, onAdd: finish) }
            }
            .navigationTitle(allowsMultipleSelection ? "Add Exercises" : "Choose Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Exercise", systemImage: "plus") { newExercise = ExerciseDraft() }
                }
            }
            .sheet(item: $newExercise, onDismiss: chooseCreated) { draft in
                ExerciseEditorView(draft: draft) { createdID = $0.id }
            }
            .onChange(of: library.all.count) {
                picks.keep { library.definition(for: $0) != nil }
            }
        }
    }

    private func choose(_ id: String) {
        withAnimation(reduceMotion ? nil : Motion.row) { picks.toggle(id) }
        if !allowsMultipleSelection { finish() }
    }

    private func chooseCreated() {
        guard let id = createdID else { return }
        createdID = nil
        filter = ExerciseFilter()
        choose(id)
    }

    private func finish() {
        let chosen = picks.ids.compactMap(library.definition(for:))
        // A second tap while the sheet is closing must not add everything twice.
        guard !hasPicked, !chosen.isEmpty else { return }
        hasPicked = true
        onPick(chosen)
        dismiss()
    }
}

private struct ExercisePickRow: View {
    let exercise: ExerciseDefinition
    let showsPosition: Bool
    let picks: ExercisePickOrder
    let action: () -> Void

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        let position = showsPosition ? picks.position(of: exercise.id) : nil
        Button(action: action) {
            HStack {
                ExerciseRow(exercise: exercise, isFavorite: library.isFavorite(exercise.id))
                if showsPosition {
                    Image(systemName: symbol(for: position))
                        .font(.title2)
                        .foregroundStyle(position == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(position == nil ? [] : .isSelected)
        .accessibilityValue(position.map { String(localized: "Number \($0)") } ?? "")
    }

    /// Numbered circles exist up to 50.
    private func symbol(for position: Int?) -> String {
        guard let position else { return "circle" }
        return position <= 50 ? "\(position).circle.fill" : "checkmark.circle.fill"
    }
}

/// Shows what has been picked, in order, and adds it.
private struct ExercisePickBar: View {
    let picks: ExercisePickOrder
    let onChange: ([String]) -> Void
    let onAdd: () -> Void

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        // The stack is always there, so it can feel each pick. Only the bar reads the picks: in the picker
        // itself that would filter the whole list again on every tap.
        VStack(spacing: 0) {
            if !picks.ids.isEmpty {
                VStack {
                    Text(picks.ids.compactMap { library.definition(for: $0)?.name }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Button(action: onAdd) {
                        Text(picks.ids.count == 1 ? "Add 1 Exercise" : "Add \(picks.ids.count) Exercises")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
                .padding()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sensoryFeedback(.selection, trigger: picks.ids)
        .onChange(of: picks.ids) { onChange(picks.ids) }
    }
}

#Preview(traits: .sampleData) {
    ExercisePicker { _ in }
}
