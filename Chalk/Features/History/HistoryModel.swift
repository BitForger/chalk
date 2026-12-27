import ChalkCore
import Foundation
import Observation
import SwiftData

/// Holds the history list in memory and refreshes it after the store changes.
@Observable
final class HistoryModel {
    /// `nil` until the first load has finished.
    private(set) var workouts: [WorkoutSummary]?
    /// What the timeline shows: every week with workouts that match the search.
    private(set) var weeks: [HistoryWeek] = []
    /// By the start of the day they began on, oldest first. For the month view, which is never searched.
    private(set) var days: [Date: [WorkoutSummary]] = [:]
    private(set) var streak: WeeklyStreak?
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
            index()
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
        index()
        regroup()
    }

    private func index() {
        let calendar = Calendar.current
        let workouts = workouts ?? []
        days = Dictionary(grouping: workouts.reversed()) { calendar.startOfDay(for: $0.startedAt) }
        streak = WeeklyStreak(dates: workouts.lazy.map(\.startedAt), now: .now, calendar: calendar)
    }

    private func regroup() {
        weeks = HistoryWeek.group(workouts ?? [], query: query)
    }
}
