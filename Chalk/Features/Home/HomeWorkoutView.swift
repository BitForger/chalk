import ChalkCore
import SwiftData
import SwiftUI

/// Looks a workout up by ID, and copes with it having been deleted.
struct HomeWorkoutView: View {
    @Query private var workouts: [Workout]

    private let onDelete: () -> Void

    init(id: UUID, onDelete: @escaping () -> Void = {}) {
        self.onDelete = onDelete
        _workouts = Query(filter: #Predicate { $0.id == id })
    }

    var body: some View {
        if let workout = workouts.first {
            WorkoutDetailView(workout: workout, onDelete: onDelete)
        } else {
            ContentUnavailableView("Workout Deleted", systemImage: "trash")
        }
    }
}
