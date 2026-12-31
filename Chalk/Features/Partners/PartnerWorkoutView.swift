import ChalkCore
import SwiftUI

/// One workout of a training partner. There is nothing to change here.
struct PartnerWorkoutView: View {
    let id: PartnerWorkout.ID

    @Environment(AppModel.self) private var app
    @State private var detail: WorkoutDetail?

    var body: some View {
        let workout = app.following.partners.first { $0.id == id.partner }?.workouts.first { $0.id == id.workout }
        ScrollView {
            if let detail { WorkoutDetailContent(detail: detail) {} }
        }
        .overlay {
            if workout == nil {
                ContentUnavailableView(
                    "Workout Not Available", systemImage: "calendar",
                    description: Text("Your partner has deleted this workout or no longer shares it."))
            }
        }
        .navigationTitleWhenScrolled(detail?.title ?? "", past: 60)
        .onChange(of: workout, initial: true) { detail = workout.map { WorkoutDetail($0) } }
    }
}
