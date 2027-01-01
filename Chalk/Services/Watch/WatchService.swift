import ChalkCore
import Foundation
import HealthKit
import Observation
import OSLog
import SwiftData

/// The phone's side of the Apple Watch connection.
///
/// It sends the watch the current state after every change, and carries out the watch's commands.
/// When the watch starts recording a workout, its recorder becomes `.watch` so the phone does not
/// also write it to Health. If the watch then fails, it is set back and `health.export` is called.
@Observable
final class WatchService: WorkoutObserver {
    /// Whether the system has said which watch there is. Until then the other two mean nothing.
    private(set) var isConnected = false
    private(set) var isPaired = false
    private(set) var isWatchAppInstalled = false
    /// The last thing that went wrong. `RootView` shows it.
    var problem: (any Error)?

    @ObservationIgnored private let session: WorkoutSessionStore
    @ObservationIgnored private let library: ExerciseLibrary
    @ObservationIgnored private let restTimer: RestTimer
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let health: HealthService
    @ObservationIgnored private let defaults: UserDefaults?
    /// Set when a change was made but not stored yet. The change counts, and the user is told.
    @ObservationIgnored private var saveError: SaveError?
    @ObservationIgnored private let link = WatchLink()

    @ObservationIgnored private(set) var log: PhoneSyncLog
    @ObservationIgnored private var previousSets: [String: [WorkoutSet]] = [:]
    /// The advice by workout exercise ID, read from history once and again only when what it depends
    /// on changes.
    @ObservationIgnored private var readings: [UUID: (basis: ReadingBasis, reading: ProgressionReader.Reading?)] = [:]
    @ObservationIgnored private var wasInUse = false
    @ObservationIgnored private var wantsWatchApp = false
    @ObservationIgnored private var isSendScheduled = false
    @ObservationIgnored private var needsDelivery = false
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?

    private struct ReadingBasis: Equatable {
        var exerciseID: String
        var targets: Set<[Int?]>
        var adjustment: SessionAdjustment?
        var steps: WeightSteps
        var raisesTargets: Bool
    }

    static var isSupported: Bool { WatchLink.isSupported }
    private static let logKey = "watchSyncLog"
    private static let logger = Logger(subsystem: "dev.bitforger.chalk", category: "Watch")

    init(
        session: WorkoutSessionStore, library: ExerciseLibrary, restTimer: RestTimer,
        settings: AppSettings, health: HealthService,
        defaults: UserDefaults? = nil
    ) {
        self.session = session
        self.library = library
        self.restTimer = restTimer
        self.settings = settings
        self.health = health
        // A temporary store must not tell the watch about the workouts of the real one.
        let isTemporary = session.context.container.configurations.contains(where: \.isStoredInMemoryOnly)
        self.defaults = defaults ?? (isTemporary ? nil : UserDefaults(suiteName: ChalkStore.appGroup) ?? .standard)
        log = self.defaults?.data(forKey: Self.logKey)
            .flatMap { try? JSONDecoder().decode(PhoneSyncLog.self, from: $0) } ?? PhoneSyncLog()

        Task { [weak self, events = link.events] in // Ends with `link`, which finishes the stream.
            for await event in events { self?.handle(event) }
        }
        restTimer.onChange { [weak self] in self?.scheduleSend() }
        // A result the watch queued while the app was closed arrives first.
        scheduleDeadline(noEarlierThan: 20)
        followSettings()
        settingsDidChange()
        // The watch may still have an answer to these, also after it was switched off.
        if !log.corrections.isEmpty || !log.waiting.isEmpty { link.activate() }
    }

    // MARK: Settings

    /// Calls `settingsDidChange` whenever something the watch shows changes outside of a workout edit.
    private func followSettings() {
        withObservationTracking {
            _ = (settings.usesWatch, settings.savesToHealth, settings.weightUnit, settings.weightSteps, settings.raisesTargets)
            _ = (settings.defaultRestSeconds, settings.startsRestAutomatically)
            _ = (library.all, library.restSeconds(for: ""), session.active)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.followSettings()
                self?.settingsDidChange()
            }
        }
    }

    private func settingsDidChange() {
        let isInUse = settings.usesWatch
        if isInUse, !wasInUse {
            link.activate()
            wantsWatchApp = session.active != nil
        }
        if let workout = session.active, workout.healthRecorder == .watch, !isInUse || !settings.savesToHealth {
            attempt { try session.setHealthRecorder(.phone, for: workout) }
        }
        if isInUse || wasInUse { scheduleSend() }
        wasInUse = isInUse
    }

    // MARK: Workout changes

    func workoutDidStart(_ workout: Workout) {
        forgetHistory()
        scheduleSend()
        wantsWatchApp = settings.usesWatch
        openWatchAppIfWanted()
    }

    func workoutDidChange(_ workout: Workout) { scheduleSend() }

    func workoutDidFinish(_ workout: Workout) {
        wantsWatchApp = false
        forgetHistory() // These may be deleted before the next workout, for example by restoring a backup.
        update { log in
            log.markEnded(workout.id)
            if workout.healthRecorder == .watch, workout.healthKitID == nil {
                log.wait(for: workout.id, until: .now.addingTimeInterval(HealthHandoff.patience))
            }
        }
        scheduleDeadline()
        scheduleSend(mustArrive: true)
    }

    func workoutDidDiscard(id: UUID) {
        wantsWatchApp = false
        forgetHistory()
        update { $0.markEnded(id) }
        scheduleSend(mustArrive: true)
    }

    /// The phone writes its own samples again after an edit. For the others the watch has to do it.
    func finishedWorkoutDidChange(_ workout: Workout) {
        if workout.healthRecorder == .watch, let end = workout.endedAt {
            correct(workout.id, .times(start: workout.startedAt, end: end))
        }
        finishedWorkoutsDidChange()
    }

    /// iCloud brought changes, which may be to what is kept here from earlier workouts.
    func storeDidChange() { finishedWorkoutsDidChange() }

    /// The recorder of a deleted workout is unknown, so the watch looks whether it wrote a sample.
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) {
        update { $0.stopWaiting(for: id) }
        if log.hasMetWatch { correct(id, .deleted) }
        finishedWorkoutsDidChange()
    }

    private func finishedWorkoutsDidChange() {
        forgetHistory()
        if session.active != nil { scheduleSend() }
    }

    private func forgetHistory() {
        previousSets = [:]
        readings = [:]
    }

    private func correct(_ id: UUID, _ content: SampleCorrection.Content) {
        update { $0.correct(id, content) }
        if !link.isActivated { link.activate() } // Sends once activated.
        scheduleSend(mustArrive: true)
    }

    /// Starts recording on the watch, which also opens its app.
    private func openWatchAppIfWanted() {
        guard wantsWatchApp, link.isWatchAppInstalled, HKHealthStore.isHealthDataAvailable() else { return }
        wantsWatchApp = false
        Task {
            do {
                try await HKHealthStore().startWatchApp(toHandle: .strengthTraining)
            } catch {
                // Not a `problem`: a watch that is locked, off or out of reach refuses this, which is normal when it is
                // not worn. The workout goes on without it, and the user can still open the app there.
                Self.logger.error("Could not open the watch app: \(error)")
            }
        }
    }

    // MARK: Sending

    /// While the watch is switched off only the link of earlier work may be active, and no workout is sent.
    /// Sends once after all changes of the current step, for example finishing, which also stops the rest timer.
    private func scheduleSend(mustArrive: Bool = false) {
        if mustArrive { needsDelivery = true }
        guard !isSendScheduled else { return }
        isSendScheduled = true
        Task {
            isSendScheduled = false
            send()
        }
    }

    private func send() {
        guard link.isWatchAppInstalled else { return } // Sent when that changes.
        attempt {
            let state = try currentState()
            let message = WatchMessage.state(state)
            try link.setLatest(message)
            // The watch keeps recording until it hears about the end, and it may be off when a past workout is
            // edited, so these are queued as well.
            if needsDelivery {
                try link.queue(message)
                needsDelivery = false
            }
            if link.isReachable { try link.sendLive(message) }
        }
    }

    func currentState(at now: Date = .now) throws -> WatchState {
        var revision = 0
        update { revision = $0.nextRevision(at: now) }
        return WatchState(
            revision: revision, workout: settings.usesWatch ? try session.active.map(snapshot) : nil,
            endings: try log.ended.compactMap(ending), applied: log.applied, failures: log.failures,
            corrections: log.corrections)
    }

    private func snapshot(of workout: Workout) throws -> WorkoutSnapshot {
        let history = WorkoutHistory(context: session.context)
        for exercise in workout.orderedExercises where previousSets[exercise.exerciseID] == nil {
            previousSets[exercise.exerciseID] = try history.previousSets(for: exercise.exerciseID)
        }
        let rest = restTimer.endDate.flatMap { end in
            end > .now ? WorkoutSnapshot.Rest(end: end, duration: restTimer.duration) : nil
        }
        let plans = PlanStore(context: session.context)
        let isFromPlan = try workout.routineID.flatMap { try plans.plan(containing: $0) } != nil
        let adjustment = isFromPlan ? try session.adjustment(of: workout) : nil
        var advice: [UUID: ProgressionReader.Reading] = [:]
        for exercise in workout.orderedExercises {
            advice[exercise.id] = try reading(of: exercise, adjustment: adjustment)
        }
        return WorkoutSnapshot(
            workout,
            units: DisplayUnits(weight: settings.weightUnit, usesMiles: Locale.current.measurementSystem != .metric),
            savesToHealth: settings.savesToHealth, startsRest: settings.startsRestAutomatically, rest: rest, definition: library.definition(for:),
            previous: { previousSets[$0] ?? [] }, restSeconds: restSeconds,
            isLighter: isFromPlan ? adjustment?.isLighter == true : nil, advice: { advice[$0.id] })
    }

    private func reading(of exercise: WorkoutExercise, adjustment: SessionAdjustment?) throws -> ProgressionReader.Reading? {
        let basis = ReadingBasis(
            exerciseID: exercise.exerciseID,
            targets: Set(exercise.orderedSets.filter(ProgressionReader.isWorking).map {
                [$0.targetRepsLower, $0.targetRepsUpper]
            }),
            adjustment: adjustment, steps: settings.weightSteps, raisesTargets: settings.raisesTargets)
        if let known = readings[exercise.id], known.basis == basis { return known.reading }
        let reading = try ProgressionReader(context: session.context, settings: settings)
            .reading(for: exercise, definition: library.definition(for: exercise))
        readings[exercise.id] = (basis, reading)
        return reading
    }

    /// Forgets answers to "Did that feel steady?" that no longer apply. The phone's workout screen does this
    /// too, but it may not be open.
    private func removeOutdatedAnswers(in workout: Workout) throws {
        guard workout.isActive else { return }
        let exercises = workout.orderedExercises
        let answers = try WorkoutHistory(context: session.context).steadiness(for: exercises.map(\.id))
        guard !answers.isEmpty else { return }
        let adjustment = try session.adjustment(of: workout)
        for exercise in exercises where answers[exercise.id] != nil {
            guard let reading = try reading(of: exercise, adjustment: adjustment),
                  !reading.asksIfSteady(exercise) else { continue }
            try change { try session.setSteady(nil, for: exercise) }
        }
    }

    private func restSeconds(for exerciseID: String) -> Double {
        library.restSeconds(for: exerciseID) ?? settings.defaultRestSeconds
    }

    private func ending(of id: UUID) throws -> WorkoutEnding? {
        guard let workout = try workout(id) else { return WorkoutEnding(workoutID: id, result: .discarded) }
        return workout.endedAt.map { end in
            WorkoutEnding(
                workoutID: id,
                result: .finished(at: end, recorder: workout.healthRecorder, healthKitID: workout.healthKitID))
        }
    }

    // MARK: Receiving

    private func handle(_ event: WatchLink.Event) {
        switch event {
        case .received(.commands(let commands)):
            receive(commands)
            scheduleSend()
        case .received(.state), .sendFailed:
            break // The latest state also waits for the watch in the application context.
        case .statusChanged:
            isConnected = link.isActivated
            isPaired = link.isPaired
            isWatchAppInstalled = link.isWatchAppInstalled
            scheduleSend()
            openWatchAppIfWanted()
        }
    }

    /// Carries out commands that were not handled before. Each is remembered at once, and doing one twice
    /// after a crash changes nothing.
    func receive(_ commands: [WatchCommand]) {
        for command in log.unhandled(commands) {
            var failure: String?
            saveError = nil
            do {
                try perform(command)
                failure = saveError?.localizedDescription
            } catch {
                failure = error.localizedDescription
            }
            update { $0.markHandled(command.id, failure: failure) }
        }
    }

    /// Runs a change that counts even if it cannot be stored yet, so the steps after it still happen.
    private func change(_ work: () throws -> Void) throws {
        do {
            try work()
        } catch let error as SaveError {
            saveError = error
            problem = error
        }
    }

    private func perform(_ command: WatchCommand) throws {
        switch command.action {
        case .changeSet(let id, let change):
            try edit(id, change, isCompleted: nil, command)
        case .completeSet(let id, let change, let isCompleted):
            try edit(id, change, isCompleted: isCompleted, command)
        case .startRest(let seconds):
            startRest(seconds, for: command)
        case .setLighter(let isLighter):
            try setLighter(isLighter, command)
        case .skipRest:
            guard let start = restTimer.startDate, session.active?.id == command.workoutID else { return }
            // A rest that started later is a different one.
            if start <= command.createdAt.addingTimeInterval(Self.clockTolerance) { restTimer.stop() }
        case .finish:
            if let workout = try workoutToEnd(command) {
                let lastSet = workout.completedSets.compactMap(\.completedAt).max() ?? .distantPast
                try change { try session.finish(at: max(min(command.createdAt, .now), lastSet)) }
            }
        case .discard:
            if try workoutToEnd(command) != nil { try change { try session.discard() } }
        case .recordingStarted:
            try handOver(.started, command.workoutID)
        case .recordingFailed:
            try handOver(.failed, command.workoutID)
        case .recordingSaved(let id):
            try handOver(.saved(id), command.workoutID)
        case .sampleCorrected(let revision, let id):
            update { $0.markCorrected(command.workoutID, revision: revision) }
            if let id, let workout = try workout(command.workoutID), workout.healthRecorder == .watch,
               workout.healthKitID != id {
                try change { try session.setHealthKitID(id, for: workout) }
            }
        }
    }

    private static let clockTolerance: TimeInterval = 2

    private func edit(_ setID: UUID, _ change: SetChange, isCompleted: Bool?, _ command: WatchCommand) throws {
        guard let workout = try workout(command.workoutID) else { throw WatchCommandError.workoutMissing }
        func find() -> WorkoutSet? { workout.orderedExercises.flatMap(\.orderedSets).first { $0.id == setID } }
        // The watch may have logged a set before it heard that a lighter or shorter day took it out.
        if find() == nil, workout.isActive, isCompleted != false {
            try self.change { try session.restoreRemovedSet(setID, in: workout) }
        }
        guard let set = find() else {
            throw workout.isActive ? WatchCommandError.setMissing : .workoutEnded
        }
        // History never contains unfinished sets.
        guard workout.isActive || isCompleted != false else { throw WatchCommandError.workoutEnded }

        let values = change.applied(to: set.watchValues)
        let isCompleting = isCompleted == true && !set.isCompleted
        let isReopening = isCompleted == false && set.isCompleted
        if values != set.watchValues || isCompleting || isReopening {
            try self.change {
                try session.edit(workout) { _ in
                    set.watchValues = values
                    if isCompleting { set.completedAt = max(min(command.createdAt, .now), workout.startedAt) }
                    if isReopening { set.completedAt = nil }
                }
            }
            try removeOutdatedAnswers(in: workout)
        }
        if isCompleting, settings.startsRestAutomatically, let exerciseID = set.exercise?.exerciseID {
            startRest(restSeconds(for: exerciseID), for: command)
        }
    }

    /// Keeps a chosen time limit. Choosing what is already chosen changes nothing.
    private func setLighter(_ isLighter: Bool, _ command: WatchCommand) throws {
        guard let workout = try workout(command.workoutID) else { throw WatchCommandError.workoutMissing }
        guard workout.isActive, workout === session.active else { throw WatchCommandError.workoutEnded }
        let current = try session.adjustment(of: workout)
        guard (current?.isLighter ?? false) != isLighter else { return }
        try change { try session.adjust(isLighter: isLighter, minutes: current?.minutes) }
        try removeOutdatedAnswers(in: workout)
    }

    /// Starts the rest from the moment of the command, unless it would be over or a later one is running.
    private func startRest(_ seconds: Double, for command: WatchCommand) {
        guard session.active?.id == command.workoutID else { return }
        let start = min(command.createdAt, .now)
        guard seconds > 0, start.addingTimeInterval(seconds) > .now else { return }
        if restTimer.isRunning(), let running = restTimer.startDate, running > start { return }
        restTimer.start(seconds: seconds, at: start)
    }

    /// `nil` when the workout has already ended. Refuses if the user went on with it on the phone,
    /// because a command can arrive hours late.
    private func workoutToEnd(_ command: WatchCommand) throws -> Workout? {
        guard let workout = session.active, workout.id == command.workoutID else { return nil }
        let latest = command.createdAt.addingTimeInterval(Self.clockTolerance)
        guard workout.completedSets.allSatisfy({ ($0.completedAt ?? .distantPast) <= latest }) else {
            throw WatchCommandError.workoutContinued
        }
        return workout
    }

    // MARK: Health

    private func handOver(_ event: HealthHandoff.Event, _ id: UUID) throws {
        guard let workout = try workout(id) else {
            update { log in
                log.stopWaiting(for: id)
                log.markEnded(id)
            }
            return
        }
        let decision = HealthHandoff.decide(
            event, isActive: workout.isActive, recorder: workout.healthRecorder,
            healthKitID: workout.healthKitID, savesToHealth: settings.savesToHealth)
        switch decision {
        case .nothing: break
        case .giveToWatch: try change { try session.setHealthRecorder(.watch, for: workout) }
        case .takeBack: try change { try session.setHealthRecorder(.phone, for: workout) }
        case .takeBackAndExport:
            try change { try session.setHealthRecorder(.phone, for: workout) }
            if settings.savesToHealth { health.export(workout) }
        case .store(let healthKitID): try change { try session.setHealthKitID(healthKitID, for: workout) }
        }
        guard !workout.isActive else { return }
        update { log in
            log.stopWaiting(for: id)
            log.markEnded(id) // Tells the watch what became of its recording.
        }
    }

    /// Writes workouts from the phone when the watch has not saved them in time.
    func takeOverdueWorkouts(at date: Date = .now) {
        for id in log.overdue(at: date) {
            attempt { try handOver(.timedOut, id) }
            scheduleSend(mustArrive: true) // The watch may have saved it and has to delete its sample.
        }
    }

    private func scheduleDeadline(noEarlierThan delay: TimeInterval = 0) {
        deadlineTask?.cancel()
        guard let next = log.waiting.values.min() else { return }
        deadlineTask = Task { [weak self] in
            // At least a minute between attempts if saving keeps failing.
            try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, delay)))
            guard !Task.isCancelled, let self else { return }
            takeOverdueWorkouts()
            scheduleDeadline(noEarlierThan: 60)
        }
    }

    // MARK: Helpers

    private func workout(_ id: UUID) throws -> Workout? {
        if let active = session.active, active.id == id { return active }
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try session.context.fetch(descriptor).first
    }

    private func update(_ change: (inout PhoneSyncLog) -> Void) {
        change(&log)
        defaults?.set(try? JSONEncoder().encode(log), forKey: Self.logKey)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { problem = error }
    }
}

extension HKWorkoutConfiguration {
    static var strengthTraining: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }
}
