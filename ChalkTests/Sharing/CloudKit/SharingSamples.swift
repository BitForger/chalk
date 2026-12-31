import ChalkCore
import CloudKit
import Foundation
@testable import Chalk

nonisolated enum SharingSamples {
    static let zone = CKRecordZone.ID(zoneName: CloudKitSharing.zoneName, ownerName: "_partner")

    static func workout(_ id: UUID = UUID(), title: String = "Push", startedAt: Double = 0) -> SharedWorkout {
        SharedWorkout(
            id: id, title: title, startedAt: Date(timeIntervalSinceReferenceDate: startedAt),
            endedAt: Date(timeIntervalSinceReferenceDate: startedAt + 3600),
            exercises: [
                .init(
                    exerciseID: "bench-press", name: "Bench Press", trackingRaw: "weightAndReps",
                    primaryMusclesRaw: ["chest"], sets: [.init(kindRaw: "working", weightKilograms: 80, reps: 5)])
            ])
    }

    /// A copy whose payload has the given size.
    static func copy(bytes: Int = 10) -> SharedCopy {
        SharedCopy(id: UUID(), data: Data(count: bytes), digest: "")
    }

    static func record(_ workout: SharedWorkout, version: Int = SharedWorkout.currentVersion) throws -> CKRecord {
        let record = SharedRecord.make(from: try SharedCopy(workout), in: zone)
        record[SharedRecord.version] = version
        return record
    }
}
