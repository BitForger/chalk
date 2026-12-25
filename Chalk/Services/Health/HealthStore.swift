import Foundation

/// Permission to write workouts. iOS never tells an app whether it may read, so there is no read state.
enum HealthAccess {
    case notDetermined, denied, authorized
}

/// The parts of a finished workout that Health stores.
struct HealthWorkout: Equatable {
    let workoutID: UUID
    /// `nil` when the workout has no title.
    let title: String?
    let start: Date
    let end: Date
}

/// A workout Chalk wrote earlier.
struct HealthSample: Equatable {
    let id: UUID
    let version: Int
    let content: HealthWorkout
}

struct BodyWeight: Equatable {
    let date: Date
    let kilograms: Double
}

/// What Chalk needs from Apple Health. Tests replace it with a fake.
protocol HealthStore {
    var isAvailable: Bool { get }
    /// Health can take minutes to answer, for example after a restart, so nothing on screen may wait for this.
    func checkWriteAccess() async -> HealthAccess
    func requestAccess() async throws

    /// The samples this app wrote for one Chalk workout.
    func samples(for workoutID: UUID) async throws -> [HealthSample]
    /// Writes a workout and returns the ID of the new sample.
    func save(_ workout: HealthWorkout, version: Int) async throws -> UUID
    /// Deletes samples Chalk wrote. IDs that are gone, or belong to another app, are ignored.
    func delete(_ sampleIDs: Set<UUID>) async throws

    func bodyWeight(atOrBefore date: Date) async throws -> BodyWeight?
    func bodyWeight(atOrAfter date: Date) async throws -> BodyWeight?
}

enum HealthError: LocalizedError {
    /// Health data is encrypted while the device is locked.
    case locked

    var errorDescription: String? {
        switch self {
        case .locked: String(localized: "Health data is not available while the device is locked.")
        }
    }
}
