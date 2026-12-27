import ChalkCore
import Foundation
import Observation

/// The countdown between sets. Stores its end date, so it stays right after the app is closed.
/// Views draw it with `Text(timerInterval:)`, which needs no updates from here.
@Observable
final class RestTimer: WorkoutObserver {
    private(set) var endDate: Date?
    /// The time left at which progress is full. Taking time away leaves it alone, so the bar drops by that much.
    private(set) var duration: TimeInterval = 0
    /// When the rest began. Adding or removing time does not change it.
    private(set) var startDate: Date?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let alerts: (any RestAlerts)?
    @ObservationIgnored private var changeHandlers: [() -> Void] = []
    @ObservationIgnored private var endTask: Task<Void, Never>?

    /// The app's timer: shared storage, a notification when rest ends, and that notification's actions.
    convenience init(settings: AppSettings, defaults: UserDefaults? = UserDefaults(suiteName: ChalkStore.appGroup)) {
        let notifications = RestNotifications(settings: settings)
        self.init(defaults: defaults, alerts: notifications)
        notifications.onAction = { [weak self] action in
            switch action {
            case .add(let seconds): self?.addTime(seconds)
            case .stop: self?.stop()
            }
        }
    }

    init(defaults: UserDefaults?, alerts: (any RestAlerts)? = nil) {
        self.defaults = defaults ?? .standard
        self.alerts = alerts
        if let end = self.defaults.object(forKey: "restTimerEnd") as? Date, end > .now {
            endDate = end
            duration = self.defaults.double(forKey: "restTimerDuration")
            startDate = self.defaults.object(forKey: "restTimerStart") as? Date ?? end.addingTimeInterval(-duration)
            waitForEnd()
        }
    }

    /// For drawing the time left and progress: `duration` long, up to the end. `nil` when no timer runs.
    var interval: ClosedRange<Date>? {
        guard let endDate, isRunning() else { return nil }
        return endDate.addingTimeInterval(-max(duration, 0))...endDate
    }

    func isRunning(at date: Date = .now) -> Bool { endDate.map { $0 > date } ?? false }

    func start(seconds: TimeInterval, at date: Date = .now) {
        guard seconds > 0 else { return stop() }
        set(end: date.addingTimeInterval(seconds), duration: seconds, start: date)
    }

    /// Adds or removes time. Stops when nothing is left.
    func adjust(by seconds: TimeInterval, at date: Date = .now) {
        guard let endDate, endDate > date else { return }
        let end = endDate.addingTimeInterval(seconds)
        guard end > date else { return stop() }
        set(end: end, duration: max(duration, end.timeIntervalSince(date)), start: startDate)
    }

    /// Adds time to the running timer, or starts a new one if rest is already over.
    func addTime(_ seconds: TimeInterval) {
        if isRunning() { adjust(by: seconds) } else { start(seconds: seconds) }
    }

    func stop() { set(end: nil, duration: 0, start: nil) }

    /// Plays the newly chosen sound. A rest that is already running will end with it too.
    func soundDidChange() {
        alerts?.playSound()
        if let endDate, isRunning() { alerts?.schedule(at: endDate) }
    }

    /// Called after every start, adjustment and stop, and when the time runs out.
    func onChange(_ handler: @escaping () -> Void) { changeHandlers.append(handler) }

    /// Returns once the notification matches the timer. Background work waits for this before the app is suspended.
    func finishScheduling() async { await alerts?.finishScheduling() }

    func workoutDidFinish(_ workout: Workout) { stop() }
    func workoutDidDiscard(id: UUID) { stop() }

    private func set(end: Date?, duration: TimeInterval, start: Date?) {
        store(end: end, duration: duration, start: start)
        if let end { alerts?.schedule(at: end) } else { alerts?.cancel() }
        waitForEnd()
        changeHandlers.forEach { $0() }
    }

    private func store(end: Date?, duration: TimeInterval, start: Date?) {
        endDate = end
        self.duration = duration
        startDate = start
        defaults.set(end, forKey: "restTimerEnd")
        defaults.set(duration, forKey: "restTimerDuration")
        defaults.set(start, forKey: "restTimerStart")
    }

    private func waitForEnd() {
        endTask?.cancel()
        endTask = nil
        guard let endDate else { return }
        endTask = Task { [weak self] in
            while !Task.isCancelled, endDate > .now {
                try? await Task.sleep(for: .seconds(endDate.timeIntervalSinceNow))
            }
            guard !Task.isCancelled else { return }
            self?.timeRanOut(at: endDate)
        }
    }

    /// Leaves the scheduled notification alone: it may be a moment from being delivered.
    private func timeRanOut(at end: Date) {
        store(end: nil, duration: 0, start: nil)
        alerts?.restDidEnd(at: end)
        changeHandlers.forEach { $0() }
    }
}
