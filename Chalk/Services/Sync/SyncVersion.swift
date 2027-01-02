import ChalkCore
import CloudKit

/// The newest version of the store that any of the user's devices uses, kept in their own iCloud. A device with an
/// older one does not know the newer values and never receives them, so it asks the user to update Chalk.
///
/// Apps from before this was added cannot ask. They do not know about it.
nonisolated enum SyncVersion {
    static let type = "SyncVersion"
    static let version = "version"
    /// The only one. In the default zone, apart from what SwiftData syncs.
    static let id = CKRecord.ID(recordName: "SyncVersion")

    static var own: Int { CurrentSchema.versionIdentifier.major }

    /// Makes sure that iCloud knows the version of this device, and returns the newest.
    static func exchangeWithICloud(_ own: Int) async throws -> Int {
        let database = CKContainer(identifier: ChalkStore.cloudContainer).privateCloudDatabase
        return try await exchange(own, read: {
            do { return try await database.record(for: id) } catch let error as CKError where error.code == .unknownItem {
                return nil
            }
        }, write: { _ = try await database.save($0) })
    }

    /// `write` fails with `serverRecordChanged` when another device was faster, as `CKDatabase.save` does.
    static func exchange(
        _ own: Int, read: () async throws -> CKRecord?, write: (CKRecord) async throws -> Void
    ) async throws -> Int {
        var attemptsLeft = 3
        while true {
            let record = try await read() ?? CKRecord(recordType: type, recordID: id)
            // Never lowered: that would silence the other devices.
            if let newest = record[version] as? Int, newest >= own { return newest }
            record[version] = own
            do {
                try await write(record)
                return own
            } catch let error as CKError where error.code == .serverRecordChanged && attemptsLeft > 1 {
                attemptsLeft -= 1
            }
        }
    }
}
