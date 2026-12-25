import Foundation
import HealthKit

/// The real Apple Health.
struct HealthKitStore: HealthStore {
    private let store = HKHealthStore()
    private let bodyMass = HKQuantityType(.bodyMass)
    /// One queue, so however often Health is asked while it does not answer, only one thread waits.
    private static let accessQueue = DispatchQueue(label: "dev.bitforger.chalk.health-access", qos: .userInitiated)

    var isAvailable: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-health-unavailable") { return false }
        #endif
        return HKHealthStore.isHealthDataAvailable()
    }

    /// `authorizationStatus(for:)` blocks its thread until Health answers. On the main thread it froze the launch.
    func checkWriteAccess() async -> HealthAccess {
        let status = await withCheckedContinuation { continuation in
            Self.accessQueue.async { [store] in
                continuation.resume(returning: store.authorizationStatus(for: .workoutType()))
            }
        }
        return switch status {
        case .sharingAuthorized: .authorized
        case .sharingDenied: .denied
        default: .notDetermined
        }
    }

    func requestAccess() async throws {
        try await store.requestAuthorization(toShare: [.workoutType()], read: [bodyMass])
    }

    // MARK: Workouts

    func samples(for workoutID: UUID) async throws -> [HealthSample] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: .default()),
            HKQuery.predicateForObjects(
                withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [workoutID.uuidString]),
        ])
        return try await workouts(matching: predicate).map { workout in
            HealthSample(
                id: workout.uuid,
                version: (workout.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.intValue ?? 0,
                content: HealthWorkout(
                    workoutID: workoutID,
                    title: workout.metadata?[HKMetadataKeyWorkoutBrandName] as? String,
                    start: workout.startDate, end: workout.endDate))
        }
    }

    /// Only facts Chalk knows are written. It does not measure energy, so none is added.
    func save(_ workout: HealthWorkout, version: Int) async throws -> UUID {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        var metadata: [String: Any] = [
            HKMetadataKeyExternalUUID: workout.workoutID.uuidString,
            HKMetadataKeySyncIdentifier: "dev.bitforger.chalk.workout.\(workout.workoutID.uuidString)",
            HKMetadataKeySyncVersion: version,
        ]
        metadata[HKMetadataKeyWorkoutBrandName] = workout.title
        let saved: HKWorkout?
        do {
            try await builder.beginCollection(at: workout.start)
            try await builder.addMetadata(metadata)
            try await builder.endCollection(at: workout.end)
            saved = try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
            throw translated(error)
        }
        // No error and no workout means it was saved but cannot be read back while locked.
        // The next attempt finds it by its workout ID.
        guard let saved else { throw HealthError.locked }
        return saved.uuid
    }

    func delete(_ sampleIDs: Set<UUID>) async throws {
        guard !sampleIDs.isEmpty else { return }
        let own = HKSource.default().bundleIdentifier
        let found = try await workouts(matching: HKQuery.predicateForObjects(with: sampleIDs))
        let fromPhone = found.filter { $0.sourceRevision.source.bundleIdentifier == own }
        let fromWatch = found.filter { $0.sourceRevision.source.bundleIdentifier.hasPrefix(own + ".") }
        // The watch app deletes its own samples as well, so it does not matter if Health refuses this.
        if !fromWatch.isEmpty { try? await store.delete(fromWatch) }
        guard !fromPhone.isEmpty else { return }
        do { try await store.delete(fromPhone) } catch { throw translated(error) }
    }

    private func workouts(matching predicate: NSPredicate) async throws -> [HKWorkout] {
        do {
            return try await HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
                .result(for: store)
        } catch {
            throw translated(error)
        }
    }

    // MARK: Body weight

    func bodyWeight(atOrBefore date: Date) async throws -> BodyWeight? {
        try await bodyWeight(
            matching: NSPredicate(format: "%K <= %@", HKPredicateKeyPathStartDate, date as NSDate), order: .reverse)
    }

    func bodyWeight(atOrAfter date: Date) async throws -> BodyWeight? {
        try await bodyWeight(
            matching: NSPredicate(format: "%K >= %@", HKPredicateKeyPathStartDate, date as NSDate), order: .forward)
    }

    private func bodyWeight(matching predicate: NSPredicate, order: SortOrder) async throws -> BodyWeight? {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: bodyMass, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: order)], limit: 1)
        do {
            return try await query.result(for: store).first.map {
                BodyWeight(date: $0.startDate, kilograms: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)))
            }
        } catch let error as HKError where error.code == .errorAuthorizationNotDetermined {
            return nil
        } catch {
            throw translated(error)
        }
    }

    private func translated(_ error: any Error) -> any Error {
        (error as? HKError)?.code == .errorDatabaseInaccessible ? HealthError.locked : error
    }
}
