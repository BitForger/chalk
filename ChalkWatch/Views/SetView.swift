import ChalkCore
import SwiftUI

/// The current set: turn the crown to change the highlighted number, tap the button to complete it.
struct SetView: View {
    @Environment(WatchModel.self) private var model
    @FocusState private var focus: SetField?
    @State private var isShowingExercises = Self.opensList

    var body: some View {
        if let workout = model.workout, let (exercise, index) = model.selection {
            let set = exercise.sets[index]
            // Scrolls only when large text does not fit, because the crown is needed for the numbers.
            ViewThatFits(in: .vertical) {
                // The advice is only shown where there is room to spare. It is also in the exercise list.
                if let advice = advice(for: exercise) {
                    content(exercise, index, set, workout.units, isCompact: false, advice: advice)
                }
                content(exercise, index, set, workout.units, isCompact: false)
                content(exercise, index, set, workout.units, isCompact: true)
                ScrollView { content(exercise, index, set, workout.units, isCompact: false) }
            }
            .padding(.bottom, 6)
            // The system leaves more room below the clock than the rows can spare.
            .padding(.top, -8)
            .ignoresSafeArea(edges: .bottom)
            .onAppear { focus = focus ?? exercise.tracking.fields.last }
            .onChange(of: exercise.id) { focus = exercise.tracking.fields.last }
            // Another layout above may take over, which would lose the crown.
            .onChange(of: [advice(for: exercise) == nil, workout.rest == nil]) {
                focus = focus ?? exercise.tracking.fields.last
            }
            .sheet(isPresented: $isShowingExercises) { ExerciseListView() }
        } else {
            ContentUnavailableView(
                "No Exercises", systemImage: "dumbbell", description: Text("Add exercises on your iPhone."))
        }
    }

    private func content(
        _ exercise: WorkoutSnapshot.Exercise, _ index: Int, _ set: WorkoutSnapshot.Set, _ units: DisplayUnits,
        isCompact: Bool, advice: String? = nil
    ) -> some View {
        // The rows share the height that is left, so none of it stays empty below the clock.
        let gap = Spacer(minLength: isCompact ? 1 : 5)
        return VStack(spacing: 0) {
            Button { isShowingExercises = true } label: {
                HStack(spacing: 4) {
                    Text(exercise.name).font(.headline).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows all exercises")

            SetStepper(title: set.title(at: index, of: exercise.sets), height: isCompact ? 20 : 24)

            gap

            HStack(spacing: 6) {
                ForEach(exercise.tracking.fields) { field in
                    ValueTile(field: field, values: model.values, units: units, isFocused: focus == field,
                        isCompact: isCompact)
                        .focusable()
                        .focused($focus, equals: field)
                        .modifier(CrownClicks { model.adjust(field, by: $0) })
                        .onTapGesture { focus = field }
                        .accessibilityAdjustableAction { direction in
                            model.adjust(field, by: direction == .increment ? 1 : -1)
                        }
                }
            }

            gap

            SetFootnote(
                reference: set.reference(exercise.tracking, units), rest: model.workout?.rest)

            if let advice {
                Text(advice)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            gap

            Button(action: model.toggleCompleted) {
                Label(
                    set.isCompleted ? "Completed" : "Complete Set",
                    systemImage: set.isCompleted ? "checkmark.circle.fill" : "checkmark")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(isCompact ? .small : .regular)
            .tint(set.isCompleted ? .gray : .accentColor)
            .disabled(!set.isCompleted && !model.values.isLoggable(as: exercise.tracking))
            .accessibilityHint(set.isCompleted ? "Marks the set as not done" : "")
        }
        .padding(.horizontal, 4)
        .sensoryFeedback(.success, trigger: model.workout?.completedSetCount ?? 0) { $1 > $0 }
    }

    /// Before the first set of an exercise, and not over a running rest.
    private func advice(for exercise: WorkoutSnapshot.Exercise) -> String? {
        guard !exercise.sets.contains(where: { $0.isCompleted && $0.kind != .warmUp }),
              (model.workout?.rest?.end ?? .distantPast) <= .now else { return nil }
        return exercise.advice?.message
    }

    private static var opensList: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "list")
        #else
        false
        #endif
    }
}

/// Turns crown movement into whole clicks.
private struct CrownClicks: ViewModifier {
    let onClicks: (Int) -> Void
    @State private var position = 0.0
    @State private var counted = 0

    func body(content: Content) -> some View {
        content
            .digitalCrownRotation(
                $position, from: -100_000, through: 100_000, by: 1, sensitivity: .low,
                isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: position) {
                let clicks = Int(position.rounded())
                guard clicks != counted else { return }
                onClicks(clicks - counted)
                counted = clicks
            }
    }
}

private struct SetStepper: View {
    @Environment(WatchModel.self) private var model
    let title: String
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            button("Previous Set", "chevron.left", offset: -1)
            Text(title).font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            button("Next Set", "chevron.right", offset: 1)
        }
    }

    private func button(_ title: LocalizedStringKey, _ image: String, offset: Int) -> some View {
        Button(title, systemImage: image) { model.moveSelection(by: offset) }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .frame(width: 36, height: height)
            .contentShape(.rect)
            .disabled(model.neighbor(offset) == nil)
    }
}

/// The running rest, or else last time's numbers or the target. Always equally high, so a rest moves nothing.
private struct SetFootnote: View {
    @Environment(WatchModel.self) private var model
    let reference: String?
    let rest: WorkoutSnapshot.Rest?

    var body: some View {
        ZStack {
            Text(verbatim: " ").font(.headline).hidden()
            content
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder private var content: some View {
        if let rest, rest.end > .now {
            HStack {
                RestCountdown(rest: rest).font(.headline)
                Spacer()
                Button("Skip", action: model.skipRest)
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .padding(.leading, 12)
                    .contentShape(.rect)
                    .accessibilityLabel("Skip rest")
            }
        } else if let reference {
            Text(reference).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct RestCountdown: View {
    let rest: WorkoutSnapshot.Rest

    var body: some View {
        Label {
            Text(timerInterval: min(rest.end, .now)...rest.end).monospacedDigit()
        } icon: {
            Image(systemName: "timer")
        }
        .foregroundStyle(.orange)
        .accessibilityLabel("Rest")
    }
}
