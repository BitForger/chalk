import CloudKit
import Testing
@testable import Chalk

/// What starting to share does with what is already in iCloud.
@MainActor @Suite struct OwnZoneTests {
    private static let share = OwnShare(participants: [], share: CKShare(recordZoneID: CloudKitSharing.zoneID))

    private final class Steps {
        var taken: [String] = []
    }

    private func start(_ found: OwnZone..., creating error: SharingError? = nil) async throws -> [String] {
        let steps = Steps()
        var answers = found[...]
        _ = try await OwnZone.start {
            answers.removeFirst()
        } delete: {
            steps.taken.append("delete")
        } create: {
            steps.taken.append("create")
            if let error { throw error }
            return Self.share
        }
        #expect(answers.isEmpty)
        return steps.taken
    }

    @Test func anExistingShareIsKept() async throws {
        #expect(try await start(.shared(Self.share)) == [])
    }

    /// Another device could have created it since.
    @Test func aMissingZoneIsNotDeleted() async throws {
        #expect(try await start(.missing) == ["create"])
    }

    /// Its copies may be of workouts deleted long ago.
    @Test func aZoneWithoutAShareIsReplaced() async throws {
        #expect(try await start(.withoutShare) == ["delete", "create"])
    }

    @Test func theShareOfAFasterDeviceCounts() async throws {
        let conflict = SharingError.failed(code: CKError.serverRecordChanged.rawValue)
        #expect(try await start(.missing, .shared(Self.share), creating: conflict) == ["create"])
        await #expect(throws: conflict) { try await start(.missing, .missing, creating: conflict) }
        await #expect(throws: SharingError.offline) { try await start(.missing, creating: .offline) }
    }

    // MARK: Telling them apart

    private func find(zone: SharingError? = nil, share: SharingError? = nil) async throws -> String {
        let found = try await OwnZone.find {
            if let zone { throw zone }
        } share: {
            if let share { throw share }
            return Self.share
        }
        return switch found {
        case .missing: "missing"
        case .withoutShare: "without share"
        case .shared: "shared"
        }
    }

    @Test func onlyAZoneThatExistsIsWithoutShare() async throws {
        #expect(try await find() == "shared")
        #expect(try await find(share: .notShared) == "without share")
        #expect(try await find(zone: .notShared, share: .notShared) == "missing")
    }

    @Test func aFailureSaysNothingAboutTheZone() async {
        await #expect(throws: SharingError.offline) { try await find(zone: .offline) }
        await #expect(throws: SharingError.offline) { try await find(share: .offline) }
    }
}
