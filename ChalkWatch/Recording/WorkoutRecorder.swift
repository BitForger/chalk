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
    /// One queue, so only one thread waits while Health does not answer.
    private static let accessQueue = DispatchQueue(label: "dev.bitforger.chalk.health-access", qos: .userInitiated)
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var events: RecorderEvents?
    /// Whether the session belongs to a workout. Before that it only keeps the app running.
    @ObservationIgnored private(set) var isCollecting = false

    enum Failure: Error { case unavailable, notCollecting, locked }

    /// `authorizationStatus(for:)` blocks its thread until Health answers, so it must stay off the main thread.
    func canSave() async -> Bool {
        await withCheckedContinuation { continuation in
            Self.accessQueue.async { [store] in
                continuation.resume(returning: store.authorizationStatus(for: .workoutType()) == .sharingAuthorized)
            }
        }
    }

    /// Starts the session without collecting yet. Asks for permission the first time.
    func prepare() async throws {
        guard session == nil else { return }
        guard HKHealthStore.isHealthDataAvailable() else { throw Failure.unavailable }
        try await store.requestAuthorization(
            toShare: [.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)],
            read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)])
        guard session == nil else { return }
        let configuration = HKWorkoutConfiguration.strength
        let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        attach(session, configuration: configuration)
        session.startActivity(with: .now)
    }

    func start(_ workoutID: UUID, title: String, since date: Date) async throws {
        try await prepare()
        guard let builder, !isCollecting else { return }
        do {
            try await builder.addMetadata(Self.metadata(for: workoutID, title: title, version: 1))
            try await builder.beginCollection(at: min(date, .now))
            isCollecting = true
        } catch {
            stop()
            throw error
        }
    }

    /// Picks up the session of a crashed app. Returns whether there was one.
    func recover() async -> Bool {
        guard session == nil, let recovered = try? await store.recoverActiveWorkoutSession(), session == nil
        else { return false }
        attach(recovered, configuration: recovered.workoutConfiguration)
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
        try await samples(for: workoutID).first?.uuid
    }

    func deleteSample(for workoutID: UUID) async throws {
        try await delete(samples(for: workoutID))
    }

    /// Brings the sample of an edited or deleted workout up to date and returns its ID.
    /// Doing it again finds the result of the first time and changes nothing.
    func correct(_ correction: SampleCorrection) async throws -> UUID? {
        let existing = try await samples(for: correction.workoutID)
        guard case .times(let start, let end) = correction.content else {
            try await delete(existing)
            return nil
        }
        // Without a sample the user deleted it, or the watch has handed it to the iPhone long ago.
        // Writing one now could make it the second.
        guard let newest = existing.max(by: { $0.syncVersion < $1.syncVersion }) else { return nil }
        // Health may round dates a little.
        if let match = existing.first(where: {
            abs($0.startDate.timeIntervalSince(start)) < 0.01 && abs($0.endDate.timeIntervalSince(end)) < 0.01
        }) {
            try await delete(existing.filter { $0.uuid != match.uuid })
            return match.uuid
        }
        let measurements = try await measurements(of: newest, from: start, to: end)
        // Samples cannot be changed. Health replaces the old one because the new version is higher.
        let builder = HKWorkoutBuilder(
            healthStore: store, configuration: newest.workoutActivities.first?.workoutConfiguration ?? .strength,
            device: .local())
        do {
            try await builder.beginCollection(at: start)
            try await builder.addMetadata(Self.metadata(
                for: correction.workoutID, title: newest.metadata?[HKMetadataKeyWorkoutBrandName] as? String ?? "",
                version: max(correction.revision, newest.syncVersion + 1)))
            if !measurements.isEmpty { try await builder.addSamples(measurements) }
            try await builder.endCollection(at: max(start, end))
        } catch let error as HKError where
            [.errorAuthorizationDenied, .errorAuthorizationNotDetermined].contains(error.code) {
            // Heart rate and energy may not be added to the new one. Keep them rather than the exact times.
            builder.discardWorkout()
            return newest.uuid
        } catch {
            builder.discardWorkout()
            throw error
        }
        // `nil` means it is saved but the watch is locked. The next attempt finds it.
        guard let replacement = try await builder.finishWorkout() else { throw Failure.locked }
        try await delete(existing)
        return replacement.uuid
    }

    /// The heart rate and energy that belong to a workout.
    private func measurements(of workout: HKWorkout, from start: Date, to end: Date) async throws -> [HKSample] {
        let belongsToWorkout = HKQuery.predicateForObjects(from: workout)
        return try await HKSampleQueryDescriptor(
            predicates: [
                .quantitySample(type: HKQuantityType(.heartRate), predicate: belongsToWorkout),
                .quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: belongsToWorkout),
            ], sortDescriptors: []
        ).result(for: store).filter { $0.startDate >= start && $0.endDate <= end }
    }

    private func samples(for workoutID: UUID) async throws -> [HKWorkout] {
        try await HKSampleQueryDescriptor(
            predicates: [.workout(Self.predicate(for: workoutID))], sortDescriptors: []
        ).result(for: store)
    }

    /// Ignores samples that are already gone.
    private func delete(_ samples: [HKWorkout]) async throws {
        let ids = Set(samples.map(\.uuid))
        guard !ids.isEmpty else { return }
        let left = try await HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObjects(with: ids))], sortDescriptors: []
        ).result(for: store)
        if !left.isEmpty { try await store.delete(left) }
    }

    /// The iPhone finds workouts by the same key and form.
    private static func predicate(for workoutID: UUID) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: .default()),
            HKQuery.predicateForObjects(
                withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [workoutID.uuidString]),
        ])
    }

    private static func metadata(for workoutID: UUID, title: String, version: Int) -> [String: Any] {
        var metadata: [String: Any] = [
            HKMetadataKeyExternalUUID: workoutID.uuidString,
            HKMetadataKeySyncIdentifier: "dev.bitforger.chalk.workout.\(workoutID.uuidString)",
            HKMetadataKeySyncVersion: version,
        ]
        if !title.isEmpty { metadata[HKMetadataKeyWorkoutBrandName] = title }
        return metadata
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

extension HKWorkoutConfiguration {
    fileprivate static var strength: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }
}

extension HKWorkout {
    fileprivate var syncVersion: Int { (metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.intValue ?? 0 }
}
