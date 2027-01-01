import ChalkCore
import SwiftData
import SwiftUI

/// Looks a workout up by ID, and copes with it being deleted, before or while it is shown.
struct HomeWorkoutView: View {
    @Query private var workouts: [Workout]
    /// Kept once found, so that a deletion does not take the detail and an editor open on it away with what was
    /// typed there. The detail closes by itself.
    @State private var found: Workout?

    private let onDelete: () -> Void

    init(id: UUID, onDelete: @escaping () -> Void = {}) {
        self.init(#Predicate { $0.id == id }, onDelete: onDelete)
    }

    /// For History, whose list knows a workout by the store's own identifier.
    init(id: PersistentIdentifier, onDelete: @escaping () -> Void) {
        self.init(#Predicate { $0.persistentModelID == id }, onDelete: onDelete)
    }

    private init(_ filter: Predicate<Workout>, onDelete: @escaping () -> Void) {
        self.onDelete = onDelete
        _workouts = Query(filter: filter)
    }

    var body: some View {
        if let workout = found ?? workouts.first {
            WorkoutDetailView(workout: workout, onDelete: onDelete)
                .onAppear { found = workout }
        } else {
            ContentUnavailableView("Workout Deleted", systemImage: "trash")
        }
    }
}
