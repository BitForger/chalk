import CloudKit
import Foundation

nonisolated extension SharingError {
    /// Whose zone a call was about. The same error means something else for each.
    enum Zone {
        case own, partner
    }

    /// The `SharingError` for anything a CloudKit call throws, or `CancellationError` if the call was cancelled.
    static func mapped(_ error: any Error, zone: Zone) -> any Error {
        if error is SharingError || error is CancellationError { return error }
        guard let error = error as? CKError else {
            let isNetwork = (error as NSError).domain == NSURLErrorDomain
            return isNetwork ? SharingError.offline : SharingError.failed(code: (error as NSError).code)
        }
        switch error.code {
        case .operationCancelled:
            return CancellationError()
        case .partialFailure:
            return mostTelling(of: error.partialErrorsByItemID.map { Array($0.values) } ?? [], zone: zone)
                ?? SharingError.failed(code: error.errorCode)
        case .notAuthenticated:
            return SharingError.noAccount
        case .managedAccountRestricted:
            return SharingError.restricted
        case .networkUnavailable, .networkFailure, .serverResponseLost:
            return SharingError.offline
        // An account that is not ready yet is not a missing one: nothing may be turned off or deleted because of it.
        case .requestRateLimited, .zoneBusy, .serviceUnavailable, .accountTemporarilyUnavailable:
            return SharingError.busy(retryAfter: error.retryAfterSeconds)
        case .quotaExceeded:
            return SharingError.storageFull
        case .zoneNotFound, .userDeletedZone, .unknownItem:
            return zone == .own ? SharingError.notShared : SharingError.accessRemoved
        case .permissionFailure where zone == .partner:
            return SharingError.accessRemoved
        // Among them `participantMayNeedVerification` (33): the invitation went to an address that is not in this account.
        default:
            return SharingError.failed(code: error.errorCode)
        }
    }

    /// The one error to show for several items: what stops everything comes before what went wrong with one of them.
    static func mostTelling(of errors: [any Error], zone: Zone) -> (any Error)? {
        // These items failed only because another did.
        let causes = errors.filter { ($0 as? CKError)?.code != .batchRequestFailed }
        return (causes.isEmpty ? errors : causes).map { mapped($0, zone: zone) }.min { rank($0) < rank($1) }
    }

    private static func rank(_ error: any Error) -> (Int, Double) {
        switch error as? SharingError {
        case nil: (0, 0)
        case .noAccount: (1, 0)
        case .restricted: (2, 0)
        case .notShared, .otherAccount, .accessRemoved, .ownInvitation: (3, 0)
        case .storageFull: (4, 0)
        // The longest wait first.
        case .busy(let retryAfter): (5, -(retryAfter ?? 0))
        case .offline: (6, 0)
        case .failed(let code): (7, Double(code))
        }
    }
}

nonisolated extension CKError {
    /// Whether what the call was about does not exist, or not any more.
    var meansMissing: Bool { [.zoneNotFound, .userDeletedZone, .unknownItem].contains(code) }
}
