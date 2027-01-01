import ChalkCore
import CloudKit
import Foundation

nonisolated extension PartnerChanges {
    /// The workouts among what changed in a partner's zone.
    init<Token>(_ changes: ZoneChanges<Token>, token: Data?) {
        // `nil` for one that cannot be read.
        var found: [UUID: SharedWorkout?] = [:]
        for record in changes.records {
            guard let id = SharedRecord.workoutID(of: record.recordID, type: record.recordType) else { continue }
            found.updateValue(SharedRecord.workout(in: record), forKey: id)
        }
        self.init(
            isComplete: changes.isComplete,
            workouts: found.values.compactMap(\.self).sorted { ($1.startedAt, $1.id) < ($0.startedAt, $0.id) },
            deleted: changes.deleted.compactMap { SharedRecord.workoutID(of: $0.key, type: $0.value) }.sorted(),
            unreadable: found.filter { $0.value == nil }.keys.sorted(), token: token)
    }
}
