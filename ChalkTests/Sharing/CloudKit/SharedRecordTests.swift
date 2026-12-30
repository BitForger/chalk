import ChalkCore
import CloudKit
import Foundation
import Testing
@testable import Chalk

@Suite struct SharedRecordTests {
    @Test func survivesTheRoundTrip() throws {
        let workout = SharingSamples.workout()
        let record = try SharingSamples.record(workout)
        #expect(record.recordType == "SharedWorkout")
        #expect(record.recordID.recordName == workout.id.uuidString)
        #expect(record.recordID.zoneID == SharingSamples.zone)
        #expect(record["version"] as? Int == 1)
        #expect(SharedRecord.workout(in: record) == workout)
    }

    @Test func theWorkoutIsEncrypted() throws {
        let record = try SharingSamples.record(SharingSamples.workout())
        #expect(record.encryptedValues["payload"] is Data)
        #expect(record["payload"] == nil && record.encryptedValues["version"] == nil)
    }

    @Test func doesNotReadANewerVersion() throws {
        let newer = try SharingSamples.record(SharingSamples.workout(), version: SharedWorkout.currentVersion + 1)
        #expect(SharedRecord.workout(in: newer) == nil)
    }

    @Test func doesNotReadDamage() throws {
        let workout = SharingSamples.workout()
        let garbage = try SharingSamples.record(workout)
        garbage.encryptedValues["payload"] = Data("{}".utf8)
        #expect(SharedRecord.workout(in: garbage) == nil)

        let empty = try SharingSamples.record(workout)
        empty.encryptedValues["payload"] = nil as Data?
        #expect(SharedRecord.workout(in: empty) == nil)

        let withoutVersion = try SharingSamples.record(workout)
        withoutVersion["version"] = nil as Int?
        #expect(SharedRecord.workout(in: withoutVersion) == nil)

        let other = SharedCopy(id: UUID(), data: try workout.encoded(), digest: "")
        #expect(SharedRecord.workout(in: SharedRecord.make(from: other, in: SharingSamples.zone)) == nil)
    }
}
