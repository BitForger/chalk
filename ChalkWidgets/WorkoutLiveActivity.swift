import ActivityKit
import AppIntents
import ChalkCore
import SwiftUI
import WidgetKit

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenWorkoutView(state: context.state, rest: context.runningRest)
                .padding()
                .activityBackgroundTint(nil)
                .widgetURL(AppLink.workout)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.displayTitle, systemImage: "dumbbell.fill")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .foregroundStyle(.chalk)
                        .padding(.leading, 4)
                        // Next to the camera only a few letters fit.
                        .dynamicIsland(verticalPlacement: .belowIfTooWide)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ElapsedTime(startedAt: context.state.startedAt)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    // The system cuts off anything taller than 160 points, so this is tighter than the Lock Screen.
                    WorkoutProgressView(state: context.state, rest: context.runningRest, spacing: 4)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: context.runningRest == nil ? "dumbbell.fill" : "timer")
                    .foregroundStyle(.chalk)
                    .accessibilityLabel(context.runningRest == nil ? "Workout" : "Rest")
            } compactTrailing: {
                Group {
                    if let rest = context.runningRest {
                        Text(timerInterval: rest, countsDown: true)
                            .foregroundStyle(.chalk)
                    } else {
                        Text(context.state.startedAt, style: .timer)
                    }
                }
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: 52)
            } minimal: {
                if let rest = context.runningRest {
                    ProgressView(timerInterval: rest, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        Image(systemName: "timer")
                    }
                    .progressViewStyle(.circular)
                    .tint(.chalk)
                    .accessibilityLabel("Rest")
                } else {
                    Image(systemName: "dumbbell.fill")
                        .foregroundStyle(.chalk)
                        .accessibilityLabel("Workout")
                }
            }
            .widgetURL(AppLink.workout)
            .keylineTint(.chalk)
        }
    }
}

extension ActivityViewContext<WorkoutActivityAttributes> {
    /// The activity turns stale after rest ends, which hides the countdown without the app running.
    var runningRest: ClosedRange<Date>? {
        guard let rest = state.rest, !isStale, rest.upperBound > .now else { return nil }
        return rest
    }
}

extension WorkoutActivityState {
    var displayTitle: String { title.isEmpty ? String(localized: "Workout") : title }
}

struct LockScreenWorkoutView: View {
    let state: WorkoutActivityState
    let rest: ClosedRange<Date>?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label(state.displayTitle, systemImage: "dumbbell.fill")
                    .font(.headline)
                    .foregroundStyle(.chalk)
                    .lineLimit(1)
                Spacer()
                ElapsedTime(startedAt: state.startedAt)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            WorkoutProgressView(state: state, rest: rest)
        }
    }
}

/// The next set, and the countdown with its buttons while resting.
struct WorkoutProgressView: View {
    let state: WorkoutActivityState
    let rest: ClosedRange<Date>?
    var spacing: CGFloat = 10

    var body: some View {
        VStack(spacing: spacing) {
            HStack {
                nextSet
                Spacer(minLength: 8)
                if state.totalSets > 0 {
                    Text("\(state.completedSets)/\(state.totalSets)")
                        .font(.title3.bold())
                        .monospacedDigit()
                        .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
                }
            }
            if let rest {
                HStack(spacing: 8) {
                    Text(timerInterval: rest, countsDown: true)
                        .font(.title.bold())
                        .monospacedDigit()
                        .foregroundStyle(.chalk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(Text("Rest \(Text(timerInterval: rest, countsDown: true))"))
                    Button(intent: AddRestTimeIntent()) { Text("+15 s") }
                        .accessibilityLabel("Add 15 seconds")
                    Button(intent: SkipRestIntent()) { Text("Skip") }
                        .accessibilityLabel("Skip rest")
                }
                .buttonStyle(.bordered)
                .tint(.chalk)
                .lineLimit(1)
            }
        }
    }

    @ViewBuilder private var nextSet: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let next = state.nextSet {
                Text(next.exerciseName)
                    .font(.subheadline.bold())
                Group {
                    if let detail = next.detail {
                        Text("Set \(next.number) of \(next.count) · \(detail)")
                    } else {
                        Text("Set \(next.number) of \(next.count)")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            } else {
                Text(state.totalSets > 0 ? "All sets done" : "Add an exercise to begin")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Counts up by itself. The frame is needed because timer text otherwise takes all the width it can get.
struct ElapsedTime: View {
    let startedAt: Date

    var body: some View {
        Text(startedAt, style: .timer)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 80, alignment: .trailing)
            .accessibilityLabel(Text("Elapsed time \(Text(startedAt, style: .timer))"))
    }
}
