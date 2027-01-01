import ChalkCore
import CloudKit
import Foundation

nonisolated extension SharedCopy: Uploadable {
    var uploadBytes: Int { data.count + 500 }
}

/// How a workout is stored in iCloud: its ID as the record's name, and the rest encrypted.
nonisolated enum SharedRecord {
    static let type = "SharedWorkout"
    static let version = "version"
    static let payload = "payload"

    static func id(_ workout: UUID, in zone: CKRecordZone.ID) -> CKRecord.ID {
        CKRecord.ID(recordName: workout.uuidString, zoneID: zone)
    }

    static func make(from copy: SharedCopy, in zone: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: type, recordID: id(copy.id, in: zone))
        record[version] = SharedWorkout.currentVersion
        record.encryptedValues[payload] = copy.data
        return record
    }

    /// `nil` for other records of the zone, such as its share.
    static func workoutID(of id: CKRecord.ID, type: CKRecord.RecordType) -> UUID? {
        type == Self.type ? UUID(uuidString: id.recordName) : nil
    }

    /// `nil` when a newer Chalk wrote it, or when it is damaged.
    static func workout(in record: CKRecord) -> SharedWorkout? {
        guard
            let version = record[version] as? Int, version <= SharedWorkout.currentVersion,
            let data = record.encryptedValues[payload] as? Data,
            let workout = try? SharedWorkout(data: data),
            // Deletions name the record, so a workout with another ID could never be removed again.
            workout.id == workoutID(of: record.recordID, type: record.recordType)
        else { return nil }
        return workout
    }
}
