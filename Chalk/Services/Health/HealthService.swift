import ChalkCore
import Foundation
import Observation
import SwiftData
import UIKit

/// Keeps finished workouts in Apple Health up to date.
///
/// A finished workout is written exactly once, by the device in `workout.healthRecorder`.
/// This service only writes workouts whose recorder is `.phone`.
///
/// Every change goes into `queue` first and is then handled by one task, one workout at a time.
/// The queue holds what should be true in the end, so an edit or delete that arrives while the same workout
/// is being saved is handled right after it.
///
/// Observers may hear of a change that could not be stored yet. Health is only touched once the change is stored,
/// and an entry stays in the queue until the sample's ID is stored too, so a relaunch cannot lose or duplicate a sample.
@Observable
final class HealthService: WorkoutObserver {
    struct Backfill: Equatable {
        var total: Int
        var saved = 0
        var failed = 0
        var isRunning = true
    }

    /// Automatic attempts per change. After that only a new change or the user starts another one.
    static let maximumFailures = 5

    /// `nil` until Health has answered for the first time.
    private(set) var access: HealthAccess?
    /// Finished workouts Health does not have. They are only written when the user asks.
    private(set) var unsavedCount = 0
    private(set) var backfill: Backfill?
    private var queue: HealthQueue

    @ObservationIgnored private let session: WorkoutSessionStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let store: any HealthStore
    @ObservationIgnored private let defaults: UserDefaults?
    /// Workouts to handle now, in order. The rest of the queue waits until the app becomes active.
    @ObservationIgnored private var ready: [UUID] = []
    @ObservationIgnored private var current: UUID?
    @ObservationIgnored private var worker: Task<Void, Never>?

    private static let queueKey = "healthQueue"

    convenience init(session: WorkoutSessionStore, settings: AppSettings) {
        // A temporary store must not mix its changes with those of the real one.
        let isTemporary = session.context.container.configurations.contains(where: \.isStoredInMemoryOnly)
        self.init(
            session: session, settings: settings, store: HealthKitStore(), defaults: isTemporary ? nil : .standard)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// `defaults` keeps the queue. Without it the queue is lost on exit.
    init(session: WorkoutSessionStore, settings: AppSettings, store: any HealthStore, defaults: UserDefaults?) {
        self.session = session
        self.settings = settings
        self.store = store
        self.defaults = defaults
        queue = defaults?.data(forKey: Self.queueKey)
            .flatMap { try? JSONDecoder().decode(HealthQueue.self, from: $0) } ?? HealthQueue()
    }

    var isAvailable: Bool { store.isAvailable }
    /// Changes that did not reach Health yet.
    var waitingCount: Int { queue.entries.count }
    var lastProblem: HealthQueue.Problem? { queue.lastProblem }

    // MARK: Permission

    /// Asks for permission if needed and turns saving on. Returns `false` if the user did not allow it.
    @discardableResult
    func turnOnSaving() async throws -> Bool {
        guard isAvailable else { return false }
        try await store.requestAccess()
        await refresh()
        guard access == .authorized else { return false }
        settings.savesToHealth = true
        retryWaiting()
        return true
    }

    /// Reads the number of unsaved workouts at once, then the current permission.
    func refresh() async {
        guard isAvailable else { return }
        do {
            unsavedCount = try session.context.fetchCount(Self.unsavedWorkouts)
        } catch {
            report(error)
        }
        access = await store.checkWriteAccess()
    }

    // MARK: Workout events

    /// Writes one finished workout. The watch service calls this when the watch failed to save it,
    /// after setting the recorder back to `.phone`.
    func export(_ workout: Workout) {
        guard settings.savesToHealth, belongsToPhone(workout), workout.healthKitID == nil else { return }
        enqueue(.save, workout.id)
    }

    func workoutDidFinish(_ workout: Workout) { export(workout) }

    /// Ignores workouts that never went to Health, such as imported ones.
    /// While saving is off the change waits, so Health is correct again once it is turned back on.
    func finishedWorkoutDidChange(_ workout: Workout) {
        guard belongsToPhone(workout), workout.healthKitID != nil || queue[workout.id] != nil else { return }
        enqueue(.save, workout.id)
    }

    /// Also runs when saving is off, so no sample outlives its workout. With permission it looks for a sample
    /// even without an ID, in case the ID was lost.
    func finishedWorkoutDidDelete(id: UUID, healthKitID: UUID?) {
        guard isAvailable else { return }
        if healthKitID != nil || queue[id] != nil || access == .authorized {
            enqueue(.delete, id, healthKitID: healthKitID)
        } else if access == nil {
            Task {
                if await store.checkWriteAccess() == .authorized { enqueue(.delete, id) }
            }
        }
    }

    private func belongsToPhone(_ workout: Workout) -> Bool {
        isAvailable && !workout.isActive && workout.healthRecorder == .phone
    }

    // MARK: Retrying

    @objc private func appDidBecomeActive() {
        Task { await refresh() }
        retryWaiting()
    }

    /// Tries every waiting change once more, except those that failed too often.
    func retryWaiting() {
        for entry in queue.entries where entry.failures < Self.maximumFailures {
            schedule(entry.workoutID)
        }
    }

    /// The user asked to try again, so earlier failures no longer count.
    func retryNow() {
        for var entry in queue.entries {
            entry.failures = 0
            queue[entry.workoutID] = entry
        }
        persist()
        retryWaiting()
    }

    /// Waits until everything that can be done now is done.
    func finishWork() async { await worker?.value }

    // MARK: Past workouts

    /// Writes every finished workout Health does not have, oldest first.
    /// Each one goes through the queue by itself, so quitting halfway loses and duplicates nothing.
    func savePastWorkouts() async {
        guard settings.savesToHealth, isAvailable, backfill?.isRunning != true else { return }
        let ids: [UUID]
        do {
            ids = try session.context.fetch(Self.unsavedWorkouts).map(\.id)
        } catch {
            return report(error)
        }
        var progress = Backfill(total: ids.count)
        backfill = progress
        for id in ids {
            guard settings.savesToHealth, await store.checkWriteAccess() == .authorized else { break }
            do {
                if let workout = try workout(id) { export(workout) }
                await finishWork()
                // Look it up again: it may have been deleted meanwhile.
                if let workout = try workout(id) {
                    if workout.healthKitID != nil { progress.saved += 1 } else { progress.failed += 1 }
                } else {
                    progress.total -= 1
                }
            } catch {
                progress.failed += 1
                report(error)
            }
            backfill = progress
        }
        progress.failed = progress.total - progress.saved
        progress.isRunning = false
        backfill = progress
        await refresh()
    }

    private static var unsavedWorkouts: FetchDescriptor<Workout> {
        let phone = HealthRecorder.phone.rawValue
        return FetchDescriptor(
            predicate: #Predicate {
                $0.endedAt != nil && $0.healthKitID == nil && $0.healthRecorderRaw == phone
            },
            sortBy: [SortDescriptor(\.startedAt)])
    }

    // MARK: Body weight

    /// The newest body weight in Health, in kilograms. `nil` if there is none or Chalk may not read it.
    func latestBodyWeight() async throws -> Double? {
        guard isAvailable else { return nil }
        return try await store.bodyWeight(atOrBefore: .distantFuture)?.kilograms
    }

    /// The body weight measured closest to a date, before or after it, in kilograms.
    func bodyWeight(closestTo date: Date) async throws -> Double? {
        guard isAvailable else { return nil }
        let candidates = [
            try await store.bodyWeight(atOrBefore: date),
            try await store.bodyWeight(atOrAfter: date),
        ].compactMap(\.self)
        return candidates.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }?
            .kilograms
    }

    // MARK: Working through the queue

    private func enqueue(_ action: HealthQueue.Action, _ id: UUID, healthKitID: UUID? = nil) {
        queue[id] = HealthQueue.Entry(workoutID: id, action: action, healthKitID: healthKitID)
        persist()
        if !ready.contains(id) { ready.append(id) }
        startWorker()
    }

    private func schedule(_ id: UUID) {
        guard id != current, !ready.contains(id) else { return }
        ready.append(id)
        startWorker()
    }

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task {
            while !ready.isEmpty {
                let id = ready.removeFirst()
                current = id
                await process(id)
                current = nil
            }
            worker = nil
            // The failed workouts of the last run have been saved since.
            if let backfill, !backfill.isRunning, backfill.failed > 0, queue.entries.isEmpty { self.backfill = nil }
            await refresh()
        }
    }

    private func process(_ id: UUID) async {
        // Without permission the change keeps waiting. That is not a failure.
        // The entry is read after the answer, because it may have changed meanwhile.
        guard isAvailable, await store.checkWriteAccess() == .authorized, let entry = queue[id],
            entry.action == .delete || settings.savesToHealth
        else { return }
        do {
            switch entry.action {
            case .save: guard try await save(id) else { return }
            case .delete: try await delete(entry)
            }
            // Listed again means it changed meanwhile, so it is not done yet.
            if !ready.contains(id) { queue[id] = nil }
            if queue.entries.isEmpty { queue.lastProblem = nil }
            persist()
        } catch {
            if !ready.contains(id), var entry = queue[id] {
                // Waiting for an unlock or for free storage does not use up attempts.
                switch error {
                case HealthError.locked, is SaveError: break
                default: entry.failures += 1
                }
                queue[id] = entry
            }
            report(error)
        }
    }

    private func delete(_ entry: HealthQueue.Entry) async throws {
        try session.saveIfNeeded()
        // The app quit before the deletion was stored, so the workout is back and keeps its sample.
        if let workout = try workout(entry.workoutID) {
            if workout.healthKitID != nil { enqueue(.save, workout.id) }
            return
        }
        let samples = try await store.samples(for: entry.workoutID).map(\.id)
        try await store.delete(Set(samples + [entry.healthKitID].compactMap(\.self)))
    }

    /// Makes Health hold exactly one up-to-date sample. The new one is saved before old ones are deleted.
    /// Returns `false` if saving was turned off meanwhile and the change has to keep waiting.
    private func save(_ id: UUID) async throws -> Bool {
        let existing = try await store.samples(for: id)
        guard settings.savesToHealth else { return false }
        try session.saveIfNeeded()
        guard let workout = try workout(id), belongsToPhone(workout), let content = HealthWorkout(workout)
        else { return true }

        let sampleID: UUID
        if let match = existing.filter({ $0.content.isSame(as: content) }).max(by: { $0.version < $1.version }) {
            // Only sets changed, or the app quit before it could store the ID.
            sampleID = match.id
        } else {
            // Health ignores a version that is not higher than the one it has.
            let version = max((existing.map(\.version).max() ?? 0) + 1, Int(Date.now.timeIntervalSince1970))
            sampleID = try await store.save(content, version: version)
        }

        // Look it up again: it may have been deleted during the save.
        guard let workout = try self.workout(id) else {
            enqueue(.delete, id, healthKitID: sampleID)
            return true
        }
        let old = Set(existing.map(\.id) + [workout.healthKitID].compactMap(\.self)).subtracting([sampleID])
        // If storing the ID fails, the retry finds this sample by its workout ID and does not save another.
        let stored = Result {
            if workout.healthKitID == sampleID {
                try session.saveIfNeeded()
            } else {
                try session.setHealthKitID(sampleID, for: workout)
            }
        }
        try await store.delete(old)
        try stored.get()
        return true
    }

    private func workout(_ id: UUID) throws -> Workout? {
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try session.context.fetch(descriptor).first
    }

    private func report(_ error: any Error) {
        queue.lastProblem = HealthQueue.Problem(date: .now, message: error.localizedDescription)
        persist()
    }

    private func persist() {
        guard let defaults else { return }
        do {
            defaults.set(try JSONEncoder().encode(queue), forKey: Self.queueKey)
        } catch {
            assertionFailure("The Health queue could not be encoded: \(error)")
        }
    }
}

extension HealthWorkout {
    /// `nil` while the workout is in progress.
    init?(_ workout: Workout) {
        guard let end = workout.endedAt else { return nil }
        let title = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            workoutID: workout.id, title: title.isEmpty ? nil : title,
            start: workout.startedAt, end: max(end, workout.startedAt))
    }

    /// Dates may lose a little precision in Health.
    func isSame(as other: HealthWorkout) -> Bool {
        workoutID == other.workoutID && title == other.title
            && abs(start.timeIntervalSince(other.start)) < 0.01 && abs(end.timeIntervalSince(other.end)) < 0.01
    }
}
