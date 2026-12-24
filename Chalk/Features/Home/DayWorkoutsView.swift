import ChalkCore
import SwiftUI

/// The workouts of a day with more than one.
struct DayWorkoutsView: View {
    let day: Date
    let workouts: [LoggedWorkout]

    var body: some View {
        List(workouts) { workout in
            NavigationLink(value: HomeRoute.workout(workout.id)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.title.isEmpty ? String(localized: "Workout") : workout.title)
                    Text("\(workout.startedAt.formatted(date: .omitted, time: .shortened)), \(workout.duration.workoutLength), \(workout.setCount.inflected(.set))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if workouts.isEmpty { ContentUnavailableView("No Workouts", systemImage: "calendar") }
        }
        .navigationTitle(day.formatted(.dateTime.day().month(.wide).year()))
        .navigationBarTitleDisplayMode(.inline)
    }
}
