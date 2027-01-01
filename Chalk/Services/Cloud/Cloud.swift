import CloudKit
import Foundation

/// Chalk's iCloud container, and how its calls are made.
nonisolated enum Cloud {
    /// Made at the first call and not at launch: without the iCloud entitlement, making it stops the app.
    static let container = CKContainer(identifier: "iCloud.dev.bitforger.chalk")

    /// Identifies the iCloud account, without saying who it is. Throws as `mapping` does.
    static func accountID() async throws -> String {
        try await mapping(.own) {
            switch try await container.accountStatus() {
            case .available: try await container.userRecordID().recordName
            case .noAccount: throw SharingError.noAccount
            case .restricted: throw SharingError.restricted
            // Not `noAccount`, which means that there is nobody to share as. This passes.
            case .couldNotDetermine, .temporarilyUnavailable: throw SharingError.busy(retryAfter: nil)
            @unknown default: throw SharingError.busy(retryAfter: nil)
            }
        }
    }

    /// Without the higher priority, iOS may put a call off, and does so for as long as Low Power Mode is on.
    static func perform<Answer: Sendable>(
        in scope: CKDatabase.Scope, _ calls: @Sendable (CKDatabase) async throws -> Answer
    ) async throws -> Answer {
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        return try await container.database(with: scope).configuredWith(configuration: configuration, body: calls)
    }

    /// Throws only `SharingError`, or `CancellationError` when the task was cancelled.
    static func mapping<Answer>(_ zone: SharingError.Zone, _ calls: () async throws -> Answer) async throws -> Answer {
        do { return try await calls() } catch { throw SharingError.mapped(error, zone: zone) }
    }
}
