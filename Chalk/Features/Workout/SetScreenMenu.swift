import ChalkCore
import SwiftUI

/// Everything that is not needed for every set: options of the set, the exercise and the workout.
struct SetScreenMenu: View {
    let set: WorkoutSet
    let exercise: WorkoutExercise
    let definition: ExerciseDefinition
    let editor: WorkoutEditor
    let actions: WorkoutActions
    let onAddNote: () -> Void

    @Environment(\.confirm) private var confirm

    private static let efforts = Array(stride(from: 10.0, through: 1, by: -0.5))

    var body: some View {
        let exercises = editor.workout.orderedExercises
        let superset = WorkoutSupersets.positions(exercises)[exercise.id]
        let previous = editor.previousSet(for: set, in: exercise)
        Menu {
            Section(SetText.name(of: set, in: exercise)) {
                Picker("Set Type", systemImage: "tag", selection: Binding(
                    get: { set.kind }, set: { editor.setKind($0, of: set) })
                ) {
                    ForEach(SetKind.allCases) { Text(Self.name(of: $0)).tag($0) }
                }
                .pickerStyle(.menu)
                Picker("RPE", systemImage: "gauge.with.needle", selection: Binding(
                    get: { set.rpe }, set: { editor.setRPE($0, of: set) })
                ) {
                    Text("None").tag(Double?.none)
                    ForEach(Self.efforts, id: \.self) { Text($0.formatted()).tag(Double?.some($0)) }
                }
                .pickerStyle(.menu)
                if let previous, !set.isCompleted, let text = editor.format.text(previous, style: definition.tracking) {
                    Button("Copy Last Time (\(text))", systemImage: "arrow.counterclockwise") {
                        editor.copyPrevious(previous, to: set, style: definition.tracking)
                    }
                }
                Button("Delete Set", systemImage: "minus.circle", role: .destructive, action: requestSetDeletion)
            }
            Section(definition.name) {
                Button("Add Set", systemImage: "plus") { editor.addSet(to: exercise) }
                Button("Exercise Details", systemImage: "info.circle") { actions.showDetails(definition.id) }
                RestTimePicker(exercise: exercise, editor: editor)
                if exercise.notes.isEmpty {
                    Button("Add Note", systemImage: "note.text", action: onAddNote)
                }
                if canJoinNext(superset, in: exercises) {
                    Button("Superset with Next", systemImage: "link") { editor.joinWithNext(exercise) }
                }
                if superset != nil {
                    Button("Remove from Superset", systemImage: "link.badge.plus") { editor.leaveSuperset(exercise) }
                }
                Button("Avoid This Exercise…", systemImage: "hand.raised") {
                    actions.focus(nil)
                    actions.show(.avoid(.init(id: exercise.id, exerciseID: exercise.exerciseID)))
                }
                Button("Remove Exercise", systemImage: "trash", role: .destructive, action: requestRemoval)
            }
            Section("Workout") {
                if editor.isFromPlan || editor.adjustment != nil { AdjustTodayMenu(adjust: actions.adjust) }
                Button("Discard Workout", systemImage: "xmark", role: .destructive, action: actions.discard)
            }
        } label: {
            Label("Options for \(definition.name)", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .font(.headline)
                .frame(width: 44, height: 44)
                .background(Color(.tertiarySystemFill), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func canJoinNext(_ superset: WorkoutSupersets.Position?, in exercises: [WorkoutExercise]) -> Bool {
        guard exercise !== exercises.last else { return false }
        return superset.map { $0.index == $0.count - 1 } ?? true
    }

    private func requestSetDeletion() {
        guard editor.hasContent(set) else { return editor.remove(set) }
        confirm(Text("Delete this set?"), message: Text("Its numbers will be lost."), button: "Delete Set") {
            editor.remove(set)
        }
    }

    private func requestRemoval() { ExerciseRemoval(editor: editor, confirm: confirm).request(exercise, definition.name) }

    private static func name(of kind: SetKind) -> String {
        switch kind {
        case .working: String(localized: "Working Set")
        case .warmUp: String(localized: "Warm-Up")
        case .drop: String(localized: "Drop Set")
        case .failure: String(localized: "To Failure")
        }
    }
}

/// Removes an exercise from the workout, and asks first if it holds anything.
struct ExerciseRemoval {
    let editor: WorkoutEditor
    let confirm: ConfirmAction

    func request(_ exercise: WorkoutExercise, _ name: String) {
        guard !exercise.notes.isEmpty || exercise.orderedSets.contains(where: editor.hasContent) else {
            return editor.remove(exercise)
        }
        confirm(
            Text("Remove \(name)?"), message: Text("Its sets and notes will be deleted."), button: "Remove Exercise"
        ) { editor.remove(exercise) }
    }
}
