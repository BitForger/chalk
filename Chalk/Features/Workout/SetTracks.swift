import ChalkCore
import SwiftUI

/// The sets of an exercise as a row of short bars, like the tracks of an album. A tap goes to a set.
struct SetTracks: View {
    let exercise: WorkoutExercise
    /// The set on screen, or `nil` while resting.
    let shown: WorkoutSet?
    let editor: WorkoutEditor
    var colors = SetTrackColors()
    let onSelect: (WorkoutSet) -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let sets = exercise.orderedSets
        let style = library.definition(for: exercise).tracking
        let perRow = typeSize.isAccessibilitySize ? 3 : 6
        // Rows of the same length, so that the bars stay equally long.
        VStack(spacing: 4) {
            ForEach(Array(stride(from: 0, to: sets.count, by: perRow)), id: \.self) { start in
                HStack(alignment: .top, spacing: 8) {
                    ForEach(sets[start..<min(start + perRow, sets.count)]) { set in
                        track(set, style, isShort: sets.count > 4)
                    }
                    if start > 0 {
                        ForEach(0..<max(0, start + perRow - sets.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
            }
        }
    }

    private func track(_ set: WorkoutSet, _ style: TrackingStyle, isShort: Bool) -> some View {
        let isShown = set === shown
        let logged = set.isCompleted ? editor.format.summary(of: editor.values(of: set), style: style) : nil
        let name = SetText.name(of: set, in: exercise)
        return Button { onSelect(set) } label: {
            VStack(alignment: .leading, spacing: 6) {
                SetTrackBar(isDone: set.isCompleted, isShown: isShown, colors: colors)
                Text(logged ?? (isShort ? SetText.shortName(of: set, in: exercise) : name))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isShown ? colors.current : set.isCompleted ? colors.doneText : colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(set.isCompleted ? String(localized: "Done, \(logged ?? "")") : "")
        .accessibilityHint(isShown ? "" : String(localized: "Shows this set"))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

/// The rounds of a superset: one row of bars for each exercise in it.
struct SupersetTracks: View {
    let exercises: [WorkoutExercise]
    let shown: WorkoutSet
    let editor: WorkoutEditor

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        VStack(spacing: 0) {
            ForEach(exercises) { exercise in
                let isShown = shown.exercise === exercise
                let sets = exercise.orderedSets
                let name = library.definition(for: exercise).name
                Button { editor.show(exercise) } label: {
                    HStack(spacing: 8) {
                        Text(name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isShown ? .primary : .secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 6) {
                            ForEach(sets) {
                                SetTrackBar(isDone: $0.isCompleted, isShown: $0 === shown, colors: SetTrackColors())
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(minHeight: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityValue(
                    String(localized: "\(sets.count(where: \.isCompleted)) of \(sets.count) sets done"))
                .accessibilityAddTraits(isShown ? .isSelected : [])
            }
        }
    }
}

struct SetTrackColors {
    var done = Color.accentColor
    var doneText = Color.primary
    /// The set on screen.
    var current = Color.accentColor
    var text = Color.secondary
    var open = Color(.systemFill)

    /// On the rest screen, whose background goes from cobalt to night.
    static let rest = SetTrackColors(
        done: Brand.lilac, doneText: .white, current: .white, text: Brand.paleLilac, open: .white.opacity(0.25))
}

private struct SetTrackBar: View {
    let isDone: Bool
    let isShown: Bool
    let colors: SetTrackColors

    var body: some View {
        Capsule()
            .fill(isDone ? colors.done : isShown ? colors.current.opacity(0.22) : colors.open)
            .overlay(alignment: .leading) {
                // Has begun, so it is not only the color that tells it from the others.
                if isShown && !isDone { Capsule().fill(colors.current).frame(width: 14) }
            }
            .frame(height: 7)
    }
}
