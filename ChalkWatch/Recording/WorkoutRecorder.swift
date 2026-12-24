import ChalkCore
import Foundation
import HealthKit
import Observation

/// Runs the Health workout session, which keeps the app alive and measures heart rate and energy.
/// `WatchModel` decides when it starts, saves and stops.
@Observable
final class WorkoutRecorder {
    private(set) var isRunning = false
    private(set) var heartRate: Double?
    private(set) var activeCalories: Double?

    /// Called when the session ends without being asked, for example because another app started a workout.
    @ObservationIgnored var onInterruption: () -> Void = {}

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var events: RecorderEvents?
    @ObservationIgnored private var isCollecting = false

    enum Failure: Error { case unavailable, notCollecting }

    var canSave: Bool { store.authorizationStatus(for: .workoutType()) == .sharingAuthorized }

    /// Starts the session without collecting yet. Asks for permission the first time.
    func prepare() async throws {
        guard session == nil else { return }
        guard HKHealthStore.isHealthDataAvailable() else { throw Failure.unavailable }
        try await store.requestAuthorization(
            toShare: [.workoutType()], read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)])
        guard session == nil else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        attach(session, configuration: configuration)
        session.startActivity(with: .now)
    }

    func start(_ workoutID: UUID, since date: Date) async throws {
        try await prepare()
        guard let builder, !isCollecting else { return }
        do {
            try await builder.addMetadata([HKMetadataKeyExternalUUID: workoutID.uuidString])
            try await builder.beginCollection(at: min(date, .now))
            isCollecting = true
        } catch {
            stop()
            throw error
        }
    }

    /// Picks up the session of a crashed app. Returns whether there was one.
    func recover() async -> Bool {
        guard session == nil, let session = try? await store.recoverActiveWorkoutSession() else { return false }
        attach(session, configuration: session.workoutConfiguration)
        isCollecting = builder?.startDate != nil
        return true
    }

    /// Ends the session and writes the workout. Returns `nil` if Health saved it but cannot name it now.
    func save(endedAt date: Date) async throws -> UUID? {
        guard let session, let builder, isCollecting else { throw Failure.notCollecting }
        events?.finish()
        session.stopActivity(with: date)
        // The last samples arrive before the session reports that it stopped.
        for _ in 0..<30 where session.state != .stopped { try? await Task.sleep(for: .milliseconds(100)) }
        defer { stop(discarding: false) }
        try await builder.endCollection(at: max(date, builder.startDate ?? date))
        return try await builder.finishWorkout()?.uuid
    }

    /// Ends the session and writes nothing.
    func stop() { stop(discarding: true) }

    private func stop(discarding: Bool) {
        events?.finish()
        if discarding { builder?.discardWorkout() }
        session?.end()
        session = nil
        builder = nil
        events = nil
        isRunning = false
        isCollecting = false
        heartRate = nil
        activeCalories = nil
    }

    // MARK: Saved samples

    /// Finds a workout this app wrote earlier.
    func sampleID(for workoutID: UUID) async throws -> UUID? {
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(Self.predicate(for: workoutID))], sortDescriptors: [], limit: 1)
        return try await query.result(for: store).first?.uuid
    }

    func deleteSample(for workoutID: UUID) async throws {
        _ = try await store.deleteObjects(of: .workoutType(), predicate: Self.predicate(for: workoutID))
    }

    private static func predicate(for workoutID: UUID) -> NSPredicate {
        HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeyExternalUUID, operatorType: .equalTo, value: workoutID.uuidString)
    }

    // MARK: Session

    private func attach(_ session: HKWorkoutSession, configuration: HKWorkoutConfiguration) {
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        let events = RecorderEvents()
        session.delegate = events
        builder.delegate = events
        self.session = session
        self.builder = builder
        self.events = events
        isRunning = true
        Task { [weak self] in
            for await event in events.stream { self?.handle(event) }
        }
    }

    private func handle(_ event: RecorderEvents.Event) {
        switch event {
        case .heartRate(let value): heartRate = value
        case .activeCalories(let value): activeCalories = value
        case .interrupted:
            stop()
            onInterruption()
        }
    }
}
