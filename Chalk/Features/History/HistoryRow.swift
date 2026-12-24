import ChalkCore
import SwiftUI

/// One workout in the history list, with its swipe and long-press actions.
struct HistoryRow: View {
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    let workout: WorkoutSummary
    let onDelete: () -> Void
    @State private var isConfirmingDelete = false
    @State private var failure = ErrorThenAction()

    var body: some View {
        NavigationLink(value: workout.id) {
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.title)
                    .font(.headline)
                Text(workout.startedAt, format: .dateTime.weekday().day().month().hour().minute())
                    .font(.subheadline)
                Text(metrics)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !workout.exerciseNames.isEmpty {
                    Text(workout.exerciseNames, format: .list(type: .and, width: .narrow))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .swipeActions(edge: .trailing) {
            // Not `.destructive`: that role removes the row before the user has confirmed.
            Button("Delete", systemImage: "trash") { isConfirmingDelete = true }
                .tint(.red)
        }
        .swipeActions(edge: .leading) {
            Button("Repeat", systemImage: "arrow.clockwise", action: startAgain)
                .tint(.accentColor)
        }
        .contextMenu {
            Button("Repeat Workout", systemImage: "arrow.clockwise", action: startAgain)
            Button("Delete Workout", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
        }
        .confirmationDialog("Delete This Workout?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Workout", role: .destructive, action: delete)
        } message: {
            Text("Its sets are removed from your history and records. This can’t be undone.")
        }
        .errorAlert($failure)
    }

    private var metrics: String {
        var parts = [workout.duration.workoutLength]
        if workout.volumeKilograms > 0 {
            parts.append(settings.weightUnit.volume(fromKilograms: workout.volumeKilograms))
        }
        return parts.joined(separator: " · ")
    }

    private func startAgain() {
        do {
            // Another window may have deleted it a moment ago.
            guard let source = try session.workout(workout.id) else { return onDelete() }
            failure.attempt({ try session.startRepeat(of: source) }, then: { router.tab = .workout })
        } catch {
            failure.error = error
        }
    }

    private func delete() {
        failure.attempt({
            if let stored = try session.workout(workout.id) { try session.delete(stored) }
        }, then: onDelete)
    }
}
