import ChalkCore
import SwiftUI

/// The workouts finished last, to look at or do again.
struct RecentWorkouts: View {
    let workouts: [Workout]
    @Binding var error: (any Error)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recently Done").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(workouts) { workout in
                    if !workout.wasDeleted {
                        if workout !== workouts.first { Divider().padding(.leading, 64) }
                        RecentWorkoutRow(workout: workout, error: $error)
                    }
                }
            }
        }
    }
}

private struct RecentWorkoutRow: View {
    let workout: Workout
    @Binding var error: (any Error)?

    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.workoutCovers) private var covers

    var body: some View {
        let exercises = workout.orderedExercises
        let day = workout.startedAt.recentDay
        let length = workout.duration ?? 0
        let title = WorkoutTitle.text(
            title: workout.title, startedAt: workout.startedAt,
            primaryMuscles: exercises.flatMap { library.definition(for: $0).primaryMuscles })
        HStack(spacing: 12) {
            NavigationLink(value: HomeRoute.workout(workout.id)) {
                HStack(spacing: 12) {
                    CoverView(cover: covers.cover(routineID: workout.routineID, exerciseIDs: exercises.map(\.exerciseID)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.headline)
                        Text(length.isKnownLength ? String(localized: "\(day), \(length.workoutLength)") : day)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the workout")
            Menu {
                Button("Repeat Workout", systemImage: "arrow.clockwise", action: startAgain)
                Button("View Workout", systemImage: "list.bullet.rectangle") {
                    router.homePath.append(.workout(workout.id))
                }
            } label: {
                Label("Options for \(title)", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 7)
    }

    private func startAgain() {
        guard !workout.wasDeleted else { return }
        do { try app.startAgain(workout) } catch { self.error = error }
    }
}

extension Date {
    /// `Today`, `Thursday`, or `Dec 15` once it is a week ago.
    var recentDay: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return String(localized: "Today") }
        if calendar.isDateInYesterday(self) { return String(localized: "Yesterday") }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: self), to: .now).day ?? 7
        if days < 7 { return formatted(.dateTime.weekday(.wide)) }
        let isThisYear = calendar.isDate(self, equalTo: .now, toGranularity: .year)
        return isThisYear
            ? formatted(.dateTime.month(.abbreviated).day()) : formatted(.dateTime.month(.abbreviated).day().year())
    }
}
