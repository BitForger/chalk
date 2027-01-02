import CloudKit
import Testing
@testable import Chalk

/// The record in iCloud, without iCloud.
@MainActor @Suite struct SyncVersionTests {
    /// Keeps one record, and refuses to write like `CKDatabase` when another device was faster.
    @MainActor final class Database {
        var version: Int?
        var writes = 0
        /// Versions that other devices write between a read and a write here.
        var faster: [Int] = []

        func read() -> CKRecord? {
            version.map { version in
                let record = CKRecord(recordType: SyncVersion.type, recordID: SyncVersion.id)
                record[SyncVersion.version] = version
                return record
            }
        }

        func write(_ record: CKRecord) throws {
            if !faster.isEmpty {
                version = faster.removeFirst()
                throw CKError(.serverRecordChanged)
            }
            version = record[SyncVersion.version] as? Int
            writes += 1
        }

        func exchange(_ own: Int) async throws -> Int {
            try await SyncVersion.exchange(own, read: { self.read() }, write: { try self.write($0) })
        }
    }

    let database = Database()

    @Test(arguments: [nil, 4]) func aNewerVersionIsWritten(stored: Int?) async throws {
        database.version = stored
        #expect(try await database.exchange(5) == 5)
        #expect(database.version == 5)
    }

    @Test(arguments: [5, 6]) func theSameOrANewerOneIsLeftAlone(stored: Int) async throws {
        database.version = stored
        #expect(try await database.exchange(5) == stored)
        #expect(database.version == stored && database.writes == 0)
    }

    @Test func anotherDeviceThatWasFasterIsHeard() async throws {
        database.faster = [6]
        #expect(try await database.exchange(5) == 6)
        #expect(database.version == 6)
        database.version = 3
        database.faster = [4]
        #expect(try await database.exchange(5) == 5)
        #expect(database.version == 5)
    }

    @Test func itGivesUpWhenOthersKeepWriting() async throws {
        database.faster = [1, 2, 3, 4]
        await #expect(throws: CKError.self) { try await database.exchange(5) }
    }
}
