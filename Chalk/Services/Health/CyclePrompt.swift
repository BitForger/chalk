import ChalkCore
import Foundation
import Observation

/// The question a just started workout may ask because of the cycle. Kept in memory only, and never passed
/// on: not to storage, logs, the watch, widgets, the Live Activity or notifications.
@Observable
final class CyclePrompt: WorkoutObserver {
    /// What the question is about. Stays after it was ignored, so the screen can keep its room.
    private(set) var estimate: CycleEstimate = .unknown
    /// Whether the question still waits for an answer.
    private(set) var isAsking = false

    /// A workout that just started and has not been looked at yet. A restored one never gets here.
    @ObservationIgnored private var startedID: UUID?
    @ObservationIgnored private var workoutID: UUID?
    @ObservationIgnored private let cycle: CycleService
    /// An answer from Health later than this would push the screen around while it is being read.
    @ObservationIgnored private let patience: Duration

    init(cycle: CycleService, patience: Duration = .seconds(3)) {
        self.cycle = cycle
        self.patience = patience
    }

    /// Asks Health once for a workout that has just started. The screen does not wait for this.
    /// - Parameter isWelcome: whether a question may still appear. Checked again once Health has answered.
    func ask(about id: UUID, isWelcome: () -> Bool) async {
        guard startedID == id else { return }
        startedID = nil
        guard cycle.isOn, isWelcome() else { return }
        let start = ContinuousClock.now
        let answer = await cycle.promptEstimate(for: id)
        guard answer != .unknown, workoutID == id, ContinuousClock.now - start < patience, isWelcome() else { return }
        estimate = answer
        isAsking = true
    }

    func answer(_ answer: CyclePromptPolicy.Answer) {
        guard isAsking, let workoutID else { return }
        cycle.answer(answer, for: workoutID)
        clear()
    }

    func workoutDidStart(_ workout: Workout) {
        clear()
        (startedID, workoutID) = (workout.id, workout.id)
    }

    /// Logging a set ignores the question, which is not an answer. Also covers sets ticked on the watch.
    func workoutDidChange(_ workout: Workout) {
        guard workout.id == workoutID, !workout.completedSets.isEmpty else { return }
        isAsking = false
        workoutID = nil
    }

    func workoutDidFinish(_ workout: Workout) { end(workout.id) }

    func workoutDidDiscard(id: UUID) { end(id) }

    private func end(_ id: UUID) {
        guard id == workoutID || id == startedID else { return }
        clear()
        (startedID, workoutID) = (nil, nil)
    }

    private func clear() {
        isAsking = false
        estimate = .unknown
    }
}
