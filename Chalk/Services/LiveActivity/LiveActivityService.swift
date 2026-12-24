import ActivityKit
import ChalkCore
import OSLog
import UIKit
import WidgetKit

/// Keeps the Live Activity and widgets in step with the workout.
///
/// The Live Activity is a convenience: when it cannot be shown the workout goes on, and problems are only logged.
final class LiveActivityService: WorkoutObserver {
    private typealias WorkoutActivity = Activity<WorkoutActivityAttributes>
    private static let logger = Logger(subsystem: "dev.bitforger.chalk", category: "LiveActivity")

    private let session: WorkoutSessionStore
    private let restTimer: RestTimer
    private let settings: AppSettings

    private var activity: WorkoutActivity?
    private var work: Task<Void, Never>?
    private var needsWork = false

    init(session: WorkoutSessionStore, restTimer: RestTimer, settings: AppSettings) {
        self.session = session
        self.restTimer = restTimer
        self.settings = settings

        restTimer.onChange { [weak self] in self?.update() }
        RestCommands.connect { [weak self] in await self?.perform($0) }

        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)

        // Adopts an activity from an earlier launch and removes leftovers.
        update()
    }

    // MARK: WorkoutObserver

    func workoutDidStart(_ workout: Workout) { update() }
    func workoutDidChange(_ workout: Workout) { update() }
    func workoutDidDiscard(id: UUID) { update() }

    func workoutDidFinish(_ workout: Workout) {
        update()
        reloadWidgets()
    }

    func finishedWorkoutDidChange(_ workout: Workout) { reloadWidgets() }
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) { reloadWidgets() }

    // MARK: App events

    /// A new activity can only be started while the app is open, so one that is missing is started here.
    /// That covers workouts begun on the watch and the system's 8-hour limit.
    @objc private func appDidBecomeActive() {
        update()
        #if DEBUG
        RestTimerDemo.presentIfAsked(session: session, restTimer: restTimer)
        #endif
    }

    /// Picks up settings changed in the app, such as the weight unit, before the activity is next seen.
    @objc private func appWillResignActive() { update() }

    /// Covers changes no observer reports: routines, imports and settings.
    @objc private func appDidEnterBackground() { reloadWidgets() }

    private func reloadWidgets() { WidgetCenter.shared.reloadAllTimelines() }

    /// A button on the Live Activity. Returns when everything shown is up to date, as the app may then be suspended.
    private func perform(_ command: RestCommands.Command) async {
        switch command {
        case .add(let seconds) where session.active != nil: restTimer.addTime(seconds)
        case .add: break
        case .skip: restTimer.stop()
        }
        update()
        await restTimer.finishScheduling()
        await work?.value
    }

    // MARK: Live Activity

    /// One update runs at a time and always uses the current workout, so an older state can never win.
    private func update() {
        needsWork = true
        guard work == nil else { return }
        work = Task {
            await withBackgroundTime {
                while needsWork {
                    needsWork = false
                    await apply()
                }
                work = nil
            }
        }
    }

    private func apply() async {
        let workout = session.active
        let existing = WorkoutActivity.activities
        let plan = LiveActivityPlan(
            activeWorkoutID: workout?.id,
            existing: existing.map {
                .init(
                    id: $0.id, workoutID: $0.attributes.workoutID,
                    isRunning: $0.activityState == .active || $0.activityState == .stale)
            })
        // Read before anything is awaited, while the workout is certain to exist.
        let content = workout.map { workout in
            let rest = restTimer.interval
            // Some time after rest ends the system redraws the activity as stale, without the app having to run.
            // Until then the countdown shows 0:00.
            return ActivityContent(
                state: WorkoutActivityState(workout: workout, unit: settings.weightUnit, rest: rest),
                staleDate: rest?.upperBound)
        }
        let wasDismissed = activity?.activityState == .dismissed && activity?.attributes.workoutID == workout?.id

        await Self.end(plan.end)
        guard let workout, let content else {
            activity = nil
            return
        }
        if let kept = existing.first(where: { $0.id == plan.keep }) {
            activity = kept
            if kept.content.state != content.state { await Self.update(kept.id, to: content) }
        } else if !ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = nil
        } else if !wasDismissed, UIApplication.shared.applicationState == .active, session.active === workout {
            // Swiping the activity away means the user does not want it for this workout.
            do {
                activity = try WorkoutActivity.request(
                    attributes: WorkoutActivityAttributes(workoutID: workout.id), content: content)
            } catch {
                Self.logger.error("Could not start the Live Activity: \(error)")
            }
        }
    }

    // `Activity` is not `Sendable`, so these look it up again instead of passing it off the main actor.

    @concurrent private nonisolated static func end(_ ids: [String]) async {
        for activity in WorkoutActivity.activities where ids.contains(activity.id) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    @concurrent private nonisolated static func update(
        _ id: String, to content: ActivityContent<WorkoutActivityState>
    ) async {
        await WorkoutActivity.activities.first { $0.id == id }?.update(content)
    }
}
