import ChalkCore
import Foundation
import Observation

/// The countdown between sets. Stores its end date, so it stays right after the app is closed.
/// Views draw it with `Text(timerInterval:)`, which needs no updates from here.
@Observable
final class RestTimer: WorkoutObserver {
    private(set) var endDate: Date?
    private(set) var duration: TimeInterval = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var changeHandlers: [() -> Void] = []

    init(defaults: UserDefaults? = UserDefaults(suiteName: ChalkStore.appGroup)) {
        self.defaults = defaults ?? .standard
        if let end = self.defaults.object(forKey: "restTimerEnd") as? Date, end > .now {
            endDate = end
            duration = self.defaults.double(forKey: "restTimerDuration")
        }
    }

    func isRunning(at date: Date = .now) -> Bool { endDate.map { $0 > date } ?? false }

    func start(seconds: TimeInterval, at date: Date = .now) {
        guard seconds > 0 else { return stop() }
        set(end: date.addingTimeInterval(seconds), duration: seconds)
    }

    /// Adds or removes time. Stops when nothing is left.
    func adjust(by seconds: TimeInterval, at date: Date = .now) {
        guard let endDate, endDate > date else { return }
        let end = endDate.addingTimeInterval(seconds)
        if end > date { set(end: end, duration: max(duration + seconds, 1)) } else { stop() }
    }

    func stop() { set(end: nil, duration: 0) }

    /// Called after every start, adjustment and stop.
    func onChange(_ handler: @escaping () -> Void) { changeHandlers.append(handler) }

    func workoutDidFinish(_ workout: Workout) { stop() }
    func workoutDidDiscard(id: UUID) { stop() }

    private func set(end: Date?, duration: TimeInterval) {
        endDate = end
        self.duration = duration
        defaults.set(end, forKey: "restTimerEnd")
        defaults.set(duration, forKey: "restTimerDuration")
        changeHandlers.forEach { $0() }
    }
}
