import SwiftUI

/// Greets someone who has not finished a workout yet.
struct HomeEmptyView: View {
    let start: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Welcome to Chalk", systemImage: "figure.strengthtraining.traditional")
        } description: {
            Text("Finish your first workout and your weeks, streaks and progress will show up here.")
        } actions: {
            Button("Go to Workout", action: start).buttonStyle(.borderedProminent)
        }
    }
}
