import CloudKit
import CoreData
import Foundation
import Testing
@testable import Chalk

/// What the errors of CloudKit's events become.
@Suite struct SyncEventTests {
    private func cloudKit(_ code: CKError.Code, userInfo: [String: Any] = [:]) -> NSError {
        NSError(domain: CKErrorDomain, code: code.rawValue, userInfo: userInfo)
    }

    @Test func whatTheUserCanActOnIsNamed() {
        #expect(SharingError.ofSync(cloudKit(.notAuthenticated)) == .noAccount)
        #expect(SharingError.ofSync(cloudKit(.managedAccountRestricted)) == .restricted)
        #expect(SharingError.ofSync(cloudKit(.networkUnavailable)) == .offline)
        #expect(SharingError.ofSync(cloudKit(.quotaExceeded)) == .storageFull)
    }

    @Test func aDeviceWithoutAnAccountIsRecognized() {
        #expect(SharingError.ofSync(NSError(domain: NSCocoaErrorDomain, code: 134400)) == .noAccount)
    }

    @Test func aPartialFailureIsNamedByItsCause() {
        let error = cloudKit(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [
            CKRecord.ID(recordName: "a"): cloudKit(.batchRequestFailed),
            CKRecord.ID(recordName: "b"): cloudKit(.quotaExceeded),
        ]])
        #expect(SharingError.ofSync(error) == .storageFull)
    }

    @Test func anErrorWrappedByCoreDataIsUnwrapped() {
        let error = NSError(
            domain: NSCocoaErrorDomain, code: 1, userInfo: [NSUnderlyingErrorKey: cloudKit(.networkFailure)])
        #expect(SharingError.ofSync(error) == .offline)
    }

    /// For the sharing of workouts, a missing zone means that sharing ended.
    @Test func aMissingZoneSaysNothingAboutSharing() {
        #expect(SharingError.ofSync(cloudKit(.zoneNotFound)) == .failed(code: CKError.Code.zoneNotFound.rawValue))
    }

    @Test func aCancelledStepSaysNothing() {
        #expect(SharingError.ofSync(cloudKit(.operationCancelled)) == nil)
    }
}
