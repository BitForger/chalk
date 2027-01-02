import ChalkCore
import SwiftUI

/// One workout on the timeline, with its swipe and long-press actions.
struct TimelineRow: View {
    let workout: WorkoutSummary
    /// The line ends with the week.
    let isLast: Bool
    let onDelete: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(\.workoutCovers) private var covers
    @Environment(\.confirm) private var confirm
    @State private var failure = ErrorThenAction()

    var body: some View {
        TimelineLink(
            workout: workout, isLast: isLast,
            cover: covers.cover(routineID: workout.routineID, exerciseIDs: workout.exercises.map(\.id)))
        .swipeActions(edge: .trailing) {
            // Not `.destructive`: that role removes the row before the user has confirmed.
            Button("Delete", systemImage: "trash", action: requestDelete)
                .tint(.red)
        }
        .swipeActions(edge: .leading) {
            Button("Repeat", systemImage: "arrow.clockwise", action: startAgain)
                .tint(.accentColor)
        }
        .contextMenu {
            Button("Repeat Workout", systemImage: "arrow.clockwise", action: startAgain)
            Button("Delete Workout", systemImage: "trash", role: .destructive, action: requestDelete)
        }
        .errorAlert($failure)
    }

    private func startAgain() {
        do {
            // Another window may have deleted it a moment ago.
            guard let source = try session.workout(workout.id) else { return onDelete() }
            failure.attempt({ try app.startAgain(source) }, then: {})
        } catch {
            failure.error = error
        }
    }

    private func requestDelete() {
        confirm(
            Text("Delete This Workout?"),
            message: Text("Its sets are removed from your history and records. This can’t be undone."),
            button: "Delete Workout", action: delete)
    }

    private func delete() {
        failure.attempt({
            if let stored = try session.workout(workout.id) { try session.delete(stored) }
        }, then: onDelete)
    }
}

/// A workout with its cover on the line. Opens it.
struct TimelineLink<Workout: TimelineWorkout>: View {
    let workout: Workout
    /// The line ends with the week.
    let isLast: Bool
    let cover: WorkoutCover

    @Environment(\.dynamicTypeSize) private var typeSize

    private let coverSize = 44.0

    var body: some View {
        NavigationLink(value: workout.id) {
            HStack(alignment: .top, spacing: 14) {
                if !typeSize.isAccessibilitySize { CoverView(cover: cover, size: coverSize) }
                VStack(alignment: .leading, spacing: 8) {
                    WorkoutSummaryHeading(workout: workout)
                    WorkoutSummaryLines(workout: workout)
                }
                .padding(.bottom, 18)
            }
        }
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(alignment: .topLeading) {
            if !typeSize.isAccessibilitySize {
                Rectangle()
                    .fill(Color(.systemFill))
                    .frame(width: 2)
                    .padding(.leading, 16 + coverSize / 2 - 1)
                    .padding(.top, 8)
                    .padding(.bottom, isLast ? 12 : 0)
            }
        }
    }
}

private extension View {
    /// The usual background, which shows the selection on iPad, with something of the row's own on top.
    func listRowBackground(alignment: Alignment, @ViewBuilder _ content: () -> some View) -> some View {
        background(alignment: alignment) {
            // The row's insets are not part of it, and the line has to meet that of the next row.
            content().padding(.horizontal, -16).padding(.top, -4)
        }
    }
}

/// The title, day and length of a workout.
struct WorkoutSummaryHeading<Workout: TimelineWorkout>: View {
    let workout: Workout

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        let sets = workout.setCount.inflected(.set)
        VStack(alignment: .leading, spacing: 1) {
            layout {
                Text(workout.title).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                Text(workout.startedAt, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(workout.duration.isKnownLength ? String(localized: "\(workout.duration.workoutLength), \(sets)") : sets)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

/// Every exercise of a workout with its sets on one line, and a trophy for records.
struct WorkoutSummaryLines<Workout: TimelineWorkout>: View {
    let workout: Workout

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let distanceUnit = DistanceUnit.preferred()
        VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 8 : 4) {
            ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, exercise in
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
                layout {
                    Text(exercise.name)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if exercise.isRecord {
                            Image(systemName: "trophy.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .accessibilityLabel("New record")
                        }
                        if !exercise.sets.isEmpty {
                            Text(exercise.line(weightUnit: settings.weightUnit, distanceUnit: distanceUnit))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        }
                    }
                    // The numbers matter more than the end of a long name.
                    .layoutPriority(1)
                }
            }
        }
        .font(.subheadline)
    }
}
