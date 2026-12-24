import ChalkCore
import Foundation
import Observation
import SwiftData

/// Holds the history list in memory and refreshes it after the store changes.
@Observable
final class HistoryModel {
    /// `nil` until the first load has finished.
    private(set) var workouts: [WorkoutSummary]?
    private(set) var months: [HistoryMonth] = []
    var error: (any Error)?
    private(set) var didFail = false
    var query = "" {
        didSet { if query != oldValue { regroup() } }
    }

    /// Counts saves. The list reloads only when this moved since the last load.
    private(set) var revision = 0
    @ObservationIgnored private var loadedRevision: Int?

    func storeDidSave() { revision += 1 }
    func retry() { revision += 1 }

    func refresh(from container: ModelContainer, exercises: [ExerciseDefinition]) async {
        let target = revision
        guard loadedRevision != target else { return }
        do {
            let loaded = try await WorkoutSummary.loadAll(from: container, exercises: exercises)
            // A save during the load has already cancelled this task and started another.
            try Task.checkCancellation()
            workouts = loaded
            loadedRevision = target
            didFail = false
            regroup()
        } catch is CancellationError {
        } catch {
            self.error = error
            didFail = true
        }
    }

    /// Takes a deleted workout off the list without waiting for the reload.
    func remove(_ id: WorkoutSummary.ID) {
        workouts?.removeAll { $0.id == id }
        regroup()
    }

    private func regroup() {
        months = HistoryMonth.group(workouts ?? [], query: query)
    }
}
