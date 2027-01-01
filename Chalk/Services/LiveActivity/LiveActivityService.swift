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
    private let library: ExerciseLibrary

    /// What is suggested for the exercises of the workout, by workout exercise and exercise ID. History does not
    /// change during a workout, and reading it after every change would take time.
    private var readings: [String: ProgressionReader.Reading?] = [:]
    private var seenPlanChanges = 0

    private let defaults = UserDefaults(suiteName: ChalkStore.appGroup)
    private var work: Task<Void, Never>?
    private var needsWork = false

    init(session: WorkoutSessionStore, restTimer: RestTimer, settings: AppSettings, library: ExerciseLibrary) {
        self.session = session
        self.restTimer = restTimer
        self.settings = settings
        self.library = library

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

    func workoutDidStart(_ workout: Workout) {
        readings = [:]
        update()
    }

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
        readings = [:]
        update()
    }

    /// Picks up settings changed in the app, such as the weight unit, before the activity is next seen.
    @objc private func appWillResignActive() {
        readings = [:]
        update()
    }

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
                .init(id: $0.id, workoutID: $0.attributes.workoutID, state: .init($0.activityState))
            },
            lastStarted: lastStarted)
        // Read before anything is awaited, while the workout is certain to exist.
        let content = workout.map { workout in
            let rest = restTimer.interval
            // Some time after rest ends the system redraws the activity as stale, without the app having to run.
            // Until then the countdown shows 0:00.
            return ActivityContent(
                state: WorkoutActivityState(workout: workout, unit: settings.weightUnit, rest: rest, suggested: suggested),
                staleDate: rest?.upperBound)
        }

        let isAllowed = ActivityAuthorizationInfo().areActivitiesEnabled
        // Forget the last one, so that a new one can still be started later if that is not possible now.
        if plan.needsNew || !isAllowed { lastStarted = nil }

        await Self.end(plan.end)
        guard let workout, let content else { return }
        if let kept = existing.first(where: { $0.id == plan.keep }) {
            if kept.content.state != content.state { await Self.update(kept.id, to: content) }
        } else if plan.needsNew, isAllowed, UIApplication.shared.applicationState == .active, session.active === workout {
            do {
                _ = try WorkoutActivity.request(
                    attributes: WorkoutActivityAttributes(workoutID: workout.id), content: content)
                lastStarted = .init(workoutID: workout.id, date: .now)
            } catch {
                Self.logger.error("Could not start the Live Activity: \(error)")
            }
        }
    }

    /// The numbers the workout screen shows in an empty set that has advice.
    private func suggested(_ set: WorkoutSet) -> (weightKilograms: Double?, reps: Int?) {
        guard let exercise = set.exercise else { return (nil, nil) }
        if session.planChanges != seenPlanChanges {
            seenPlanChanges = session.planChanges
            readings = [:]
        }
        // An exercise can be swapped for another and keep its place.
        let key = "\(exercise.id) \(exercise.exerciseID)"
        if readings[key] == nil {
            do {
                readings[key] = .some(try ProgressionReader(context: session.context, settings: settings)
                    .reading(for: exercise, definition: library.definition(for: exercise)))
            } catch {
                Self.logger.error("Could not read what to suggest: \(error)")
            }
        }
        return readings[key]??.values(for: set, in: exercise) ?? (nil, nil)
    }

    private var lastStarted: LiveActivityPlan.Started? {
        get {
            defaults?.data(forKey: "liveActivityLastStarted")
                .flatMap { try? JSONDecoder().decode(LiveActivityPlan.Started.self, from: $0) }
        }
        set { defaults?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "liveActivityLastStarted") }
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

private extension LiveActivityPlan.State {
    init(_ state: ActivityState) {
        self = switch state {
        case .ended: .ended
        case .dismissed: .dismissed
        default: .running
        }
    }
}
