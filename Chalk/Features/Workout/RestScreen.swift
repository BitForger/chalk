import ChalkCore
import SwiftUI

/// The rest between two sets, readable from the bench: the time left, and the set that comes next.
/// The color behind it drains from the top as the time runs out.
struct RestScreen: View {
    let interval: ClosedRange<Date>
    let next: WorkoutSet
    let editor: WorkoutEditor
    let actions: WorkoutActions
    /// Goes back to the set that was just done.
    let onEdit: (WorkoutSet) -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let isWide = verticalSizeClass == .compact
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 12))
        GeometryReader { geometry in
            ScrollView {
                layout {
                    if isWide {
                        RestCountdownDisplay(interval: interval).frame(maxWidth: .infinity)
                        VStack(spacing: 14) {
                            done
                            Spacer(minLength: 0)
                            upcoming
                        }
                    } else {
                        done
                        RestCountdownDisplay(interval: interval).frame(maxHeight: .infinity)
                        upcoming
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: isWide ? 1000 : 600, minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(.white)
        .tint(Brand.lilac)
        .background { RestBackground(interval: interval).ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
    }

    /// The set that was just done, and the others of its exercise.
    @ViewBuilder private var done: some View {
        if let set = editor.lastCompletedSet, let exercise = set.exercise {
            let style = library.definition(for: exercise).tracking
            VStack(alignment: .leading, spacing: 12) {
                SetTracks(exercise: exercise, shown: nil, editor: editor, colors: .rest, onSelect: onEdit)
                HStack(spacing: 10) {
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Brand.night, Brand.lilac)
                            .accessibilityHidden(true)
                    }
                    Text(doneText(set, in: exercise, style))
                        .font(.headline)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { onEdit(set) } label: {
                        Text("Edit")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 36)
                            .background(.white.opacity(0.18), in: .capsule)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit the last set")
                }
                if editor.asksIfSteady(exercise) {
                    SteadyQuestion(answer: editor.steady[exercise.id]) { editor.setSteady($0, for: exercise) }
                }
            }
        }
    }

    private func doneText(_ set: WorkoutSet, in exercise: WorkoutExercise, _ style: TrackingStyle) -> String {
        let name = SetText.name(of: set, in: exercise)
        guard let text = editor.format.text(editor.values(of: set), style: style) else {
            return String(localized: "\(name) done.")
        }
        return String(localized: "\(name) done. \(text).")
    }

    @ViewBuilder private var upcoming: some View {
        if let exercise = next.exercise {
            let definition = library.definition(for: exercise)
            let isSameExercise = editor.lastCompletedSet?.exercise === exercise
            let text = editor.format.text(editor.values(of: next), style: definition.tracking)
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        ExerciseTile(exerciseID: definition.id, style: .lilac, size: 56)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Next: \(SetText.position(of: next, in: exercise))")
                            .font(.subheadline)
                            .foregroundStyle(Brand.paleLilac)
                        Text(isSameExercise ? text ?? definition.name : definition.name).font(.title3.bold())
                        if !isSameExercise, let text { Text(text).font(.subheadline).foregroundStyle(Brand.paleLilac) }
                    }
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        times
                        startButton(exercise)
                    }
                    VStack(spacing: 10) {
                        HStack(spacing: 10) { times }
                        startButton(exercise)
                    }
                }
                WorkoutFooter(set: next, definition: definition, editor: editor, actions: actions)
            }
        }
    }

    @ViewBuilder private var times: some View {
        RestTimeButton(seconds: -15, height: 64)
        RestTimeButton(seconds: 15, height: 64)
    }

    private func startButton(_ exercise: WorkoutExercise) -> some View {
        StartSetButton(title: String(localized: "Start \(SetText.name(of: next, in: exercise))"))
    }
}

/// Ends the rest. Named after the set, because that is what the user is about to do.
private struct StartSetButton: View {
    let title: String

    @Environment(RestTimer.self) private var timer

    var body: some View {
        Button { timer.stop() } label: {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(Brand.cobalt)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(.white, in: .capsule)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityHint("Ends the rest")
        .accessibilityInputLabels([title, "Skip"])
    }
}

private struct RestCountdownDisplay: View {
    let interval: ClosedRange<Date>

    var body: some View {
        VStack(spacing: 0) {
            Text("Rest").font(.title3.weight(.semibold)).foregroundStyle(Brand.paleLilac)
            Text(timerInterval: interval, countsDown: true)
                .font(.system(size: 144, weight: .bold))
                .monospacedDigit()
                .tracking(-4)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rest")
        .accessibilityValue(Text(timerInterval: interval, countsDown: true))
    }
}

private struct RestBackground: View {
    let interval: ClosedRange<Date>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Ten times a second looks smooth, because the edge moves less than a point each time.
        TimelineView(.periodic(from: interval.lowerBound, by: reduceMotion ? 1 : 0.1)) { timeline in
            GeometryReader { geometry in
                ZStack(alignment: .bottom) {
                    Brand.night
                    Brand.cobalt.frame(height: geometry.size.height * interval.fractionLeft(at: timeline.date))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
