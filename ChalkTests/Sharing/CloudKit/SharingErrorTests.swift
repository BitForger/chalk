import CloudKit
import Foundation
import Testing
@testable import Chalk

@Suite struct SharingErrorTests {
    func mapped(_ code: CKError.Code, zone: SharingError.Zone = .own, info: [String: Any] = [:]) -> SharingError? {
        SharingError.mapped(CKError(code, userInfo: info), zone: zone) as? SharingError
    }

    @Test(arguments: [
        (CKError.Code.notAuthenticated, SharingError.noAccount),
        (.managedAccountRestricted, .restricted),
        (.networkUnavailable, .offline),
        (.networkFailure, .offline),
        (.serverResponseLost, .offline),
        (.quotaExceeded, .storageFull),
        (.accountTemporarilyUnavailable, .busy(retryAfter: nil)),
        (.participantMayNeedVerification, .failed(code: 33)),
        (.missingEntitlement, .failed(code: 8)),
    ])
    func sameForBothZones(code: CKError.Code, expected: SharingError) {
        #expect(mapped(code, zone: .own) == expected)
        #expect(mapped(code, zone: .partner) == expected)
    }

    @Test(arguments: [CKError.Code.zoneNotFound, .userDeletedZone, .unknownItem])
    func missingDependsOnWhoseZone(code: CKError.Code) {
        #expect(mapped(code, zone: .own) == .notShared)
        #expect(mapped(code, zone: .partner) == .accessRemoved)
    }

    @Test func refusedMeansRemovedOnlyFromAPartner() {
        #expect(mapped(.permissionFailure, zone: .partner) == .accessRemoved)
        #expect(mapped(.permissionFailure, zone: .own) == .failed(code: 10))
    }

    @Test(arguments: [CKError.Code.requestRateLimited, .zoneBusy, .serviceUnavailable])
    func busyKeepsTheWait(code: CKError.Code) {
        #expect(mapped(code, info: [CKErrorRetryAfterKey: 12.5]) == .busy(retryAfter: 12.5))
        #expect(mapped(code) == .busy(retryAfter: nil))
    }

    @Test func cancellationStaysCancellation() {
        #expect(SharingError.mapped(CancellationError(), zone: .own) is CancellationError)
        #expect(SharingError.mapped(CKError(.operationCancelled), zone: .own) is CancellationError)
        let partial = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: ["a": CKError(.operationCancelled), "b": CKError(.networkFailure)]
        ])
        #expect(SharingError.mapped(partial, zone: .own) is CancellationError)
    }

    @Test func partialFailureTellsTheCause() {
        func partial(_ codes: CKError.Code...) -> SharingError? {
            let items = Dictionary(uniqueKeysWithValues: codes.enumerated().map { ("\($0)", CKError($1)) })
            return mapped(.partialFailure, info: [CKPartialErrorsByItemIDKey: items])
        }
        #expect(partial(.batchRequestFailed, .zoneNotFound, .batchRequestFailed) == .notShared)
        #expect(partial(.batchRequestFailed, .invalidArguments) == .failed(code: 12))
        #expect(partial(.invalidArguments, .networkFailure, .notAuthenticated) == .noAccount)
        #expect(partial(.batchRequestFailed) == .failed(code: 22))
        #expect(mapped(.partialFailure) == .failed(code: 2))
    }

    @Test func otherErrors() {
        #expect(SharingError.mapped(SharingError.ownInvitation, zone: .partner) as? SharingError == .ownInvitation)
        #expect(SharingError.mapped(URLError(.notConnectedToInternet), zone: .own) as? SharingError == .offline)
        #expect(SharingError.mapped(NSError(domain: "x", code: 7), zone: .own) as? SharingError == .failed(code: 7))
    }
}
