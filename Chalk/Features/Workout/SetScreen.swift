import ChalkCore
import SwiftUI

/// One set, filling the screen: what to do, its numbers and the button that ticks it.
struct SetScreen: View {
    let set: WorkoutSet
    let exercise: WorkoutExercise
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding
    let actions: WorkoutActions
    /// Whether the rest screen lies over this one. It has the time and its buttons too.
    let isCovered: Bool

    @Environment(ExerciseLibrary.self) private var library
    @Environment(RestTimer.self) private var restTimer
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let definition = library.definition(for: exercise)
        let next = set.isCompleted ? nil : editor.partnerWithoutRest(after: set)
        let isWide = verticalSizeClass == .compact
        VStack(spacing: 0) {
            // The keyboard's bar has the time too, and the room is needed.
            if restTimer.interval != nil, editor.focused == nil, !isCovered {
                RestTimerBar(onOpen: actions.openRest)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                    .frame(maxWidth: 600)
            }
            GeometryReader { geometry in
                let padding = isWide ? 4.0 : 10
                let layout = isWide
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                    : AnyLayout(StageLayout(minimumHeight: geometry.size.height - 2 * padding))
                ScrollView {
                    layout {
                        // No room for it above the keyboard or beside the largest text.
                        if editor.focused == nil && !typeSize.isAccessibilitySize {
                            SetPicture(
                                exerciseID: definition.id, name: definition.name, nextExerciseID: next?.exerciseID)
                                // Beside the numbers it stays whole, even if they are taller than the screen.
                                .frame(height: isWide ? max(geometry.size.height - 2 * padding, 0) : nil)
                        }
                        controls(definition, next)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, padding)
                    .frame(maxWidth: isWide ? 1000 : 600)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }
            if typeSize.isAccessibilitySize && editor.focused == nil {
                SetTransport(set: set, exercise: exercise, next: next, editor: editor, actions: actions)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
            }
        }
    }

    private func controls(_ definition: ExerciseDefinition, _ next: WorkoutExercise?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            title(definition, next)
            if editor.isFromPlan || editor.adjustment != nil, editor.workout.completedSets.isEmpty,
               editor.focused == nil {
                AdjustTodayCard(adjust: actions.adjust)
                    .padding(14)
                    .background(.fill.quaternary, in: .rect(cornerRadius: 18))
            }
            if let next {
                SupersetTracks(exercises: [exercise, next], shown: set, editor: editor)
            }
            SetTracks(exercise: exercise, shown: set, editor: editor, onSelect: editor.show)
            SetNumbers(
                set: set, position: (exercise.orderedSets.firstIndex { $0 === set } ?? 0) + 1,
                style: definition.tracking, editor: editor, focus: focus)
                .id(set.id)
            if editor.asksIfSteady(exercise) {
                SteadyQuestion(answer: editor.steady[exercise.id]) { editor.setSteady($0, for: exercise) }
            }
            if !typeSize.isAccessibilitySize {
                SetTransport(set: set, exercise: exercise, next: next, editor: editor, actions: actions)
                    .frame(maxWidth: .infinity)
            }
            WorkoutFooter(set: set, definition: definition, editor: editor, actions: actions)
        }
    }

    private func title(_ definition: ExerciseDefinition, _ next: WorkoutExercise?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Button { actions.showDetails(definition.id) } label: {
                    Text(definition.name).font(.title2.bold()).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint("Shows exercise details")
                Text(subtitle(definition, next)).foregroundStyle(.secondary)
                if let suggestion = editor.readings[exercise.id]?.suggestion {
                    Text(suggestion.message(unit: editor.format.weightUnit))
                }
                if !exercise.notes.isEmpty || editor.focused == .exerciseNotes(exercise.id)
                    || focus.wrappedValue == .exerciseNotes(exercise.id) || isAddingNote {
                    WorkoutTextField(
                        prompt: "Exercise Notes", field: .exerciseNotes(exercise.id), stored: exercise.notes,
                        editor: editor, focus: focus)
                }
                SetDetails(set: set, records: editor.records[set.id] ?? [])
            }
            .font(.subheadline)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            SetScreenMenu(
                set: set, exercise: exercise, definition: definition, editor: editor, actions: actions,
                onAddNote: addNote)
        }
    }

    /// The exercise whose note is being written for the first time.
    @State private var notedID: UUID?
    private var isAddingNote: Bool { notedID == exercise.id }

    private func addNote() {
        notedID = exercise.id
        // The field has to be on screen before it can take focus.
        Task { actions.focus(.exerciseNotes(exercise.id)) }
    }

    private func subtitle(_ definition: ExerciseDefinition, _ next: WorkoutExercise?) -> String {
        let exercises = editor.workout.orderedExercises
        var parts: [String] = []
        if WorkoutSupersets.positions(exercises)[exercise.id] != nil {
            let round = (exercise.orderedSets.firstIndex { $0 === set } ?? 0) + 1
            parts.append(String(localized: "Superset, round \(round) of \(exercise.orderedSets.count)."))
        } else {
            let number = (exercises.firstIndex { $0 === exercise } ?? 0) + 1
            parts.append(String(localized: "Exercise \(number) of \(exercises.count)."))
        }
        if let next {
            parts.append(String(localized: "Then go straight to \(library.definition(for: next).name)."))
        } else if let previous = editor.previousSet(for: set, in: exercise),
                  let text = editor.format.text(previous, style: definition.tracking) {
            parts.append(String(localized: "Last time \(text)."))
        } else if editor.isFirstTime(exercise) {
            parts.append(String(localized: "Your first time."))
        }
        return parts.joined(separator: " ")
    }
}

/// A picture above everything else. The picture gets the height the rest leaves, within limits, so that a phone of
/// any size shows the whole set without scrolling.
private struct StageLayout: Layout {
    let minimumHeight: CGFloat

    private static let spacing: CGFloat = 18
    private static let pictureHeight: ClosedRange<CGFloat> = 96...420

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        let heights = heights(width, subviews)
        return CGSize(width: width, height: max(minimumHeight, heights.reduce(0, +) + gap(subviews)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = heights(bounds.width, subviews)
        // What is left over on a tall screen goes above and below.
        var y = bounds.minY + max(0, (bounds.height - heights.reduce(0, +) - gap(subviews)) / 2)
        for (subview, height) in zip(subviews, heights) {
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + Self.spacing
        }
    }

    private func gap(_ subviews: Subviews) -> CGFloat { Self.spacing * CGFloat(max(0, subviews.count - 1)) }

    /// The last subview is as tall as it needs to be. One before it is the picture.
    private func heights(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        guard let last = subviews.last else { return [] }
        let needed = last.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        guard subviews.count > 1 else { return [needed] }
        let left = minimumHeight - needed - Self.spacing
        let limits = Self.pictureHeight
        return [min(max(left, limits.lowerBound), limits.upperBound, width), needed]
    }
}

/// The large button that ticks the set, between the ones that change the exercise.
private struct SetTransport: View {
    let set: WorkoutSet
    let exercise: WorkoutExercise
    let next: WorkoutExercise?
    let editor: WorkoutEditor
    let actions: WorkoutActions

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let position = (exercise.orderedSets.firstIndex { $0 === set } ?? 0) + 1
        let size: CGFloat = verticalSizeClass == .compact ? 72 : 92
        HStack(spacing: 28) {
            skip("backward.fill", "Previous Exercise", to: editor.neighbor(of: exercise, offset: -1))
            Button { actions.tick(set) } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(set.isCompleted ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
                    .frame(width: size, height: size)
                    .background(set.isCompleted ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.tint), in: .circle)
                    .contentShape(.circle)
                    // This symbol calls itself selected, also before the set is done.
                    .accessibilityHidden(true)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Set \(position) complete")
            .accessibilityHint(set.isCompleted ? String(localized: "Takes the tick back") : "")
            .accessibilityAddTraits(set.isCompleted ? .isSelected : [])
            skip("forward.fill", "Next Exercise", to: editor.neighbor(of: exercise, offset: 1))
        }
    }

    private func skip(_ symbol: String, _ label: LocalizedStringKey, to neighbor: WorkoutExercise?) -> some View {
        Button {
            actions.focus(nil)
            if let neighbor { editor.show(neighbor) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 30))
                .frame(width: 64, height: 64)
                .contentShape(.rect)
        }
        .buttonStyle(PressableButtonStyle())
        .foregroundStyle(neighbor == nil ? .tertiary : .primary)
        .disabled(neighbor == nil)
        .accessibilityLabel(label)
    }
}

/// Shrinks a little under the finger, so that a tap mid-set is felt.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The plates to load, and the way to the rest of the workout.
struct WorkoutFooter: View {
    let set: WorkoutSet
    let definition: ExerciseDefinition
    let editor: WorkoutEditor
    let actions: WorkoutActions

    var body: some View {
        HStack {
            if let style = definition.plateLoading {
                PlateButton(set: set, exerciseID: definition.id, style: style, editor: editor) {
                    actions.show(.plates($0))
                }
            }
            Spacer(minLength: 12)
            UpNextButton { actions.show(.upNext) }
        }
        .frame(minHeight: 44)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

struct UpNextButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Up Next", systemImage: "list.bullet")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows all exercises of this workout")
    }
}
