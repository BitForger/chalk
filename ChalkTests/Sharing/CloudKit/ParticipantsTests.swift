import CloudKit
import Testing
@testable import Chalk

@Suite struct ParticipantsTests {
    @Test func theUserIsNotTheirOwnParticipant() {
        let share = CKShare(recordZoneID: CloudKitSharing.zoneID)
        #expect(share.participants.contains { $0.role == .owner })
        #expect(OwnShare(share).participants.isEmpty)
    }

    @Test func partnersWithoutAShareAreGone() throws {
        let zone = SharingSamples.zone
        let id = Partner.ID(zoneName: zone.zoneName, ownerName: zone.ownerName)
        #expect(id.zoneID == zone)
        #expect(try Partner(zone: zone, share: .failure(CKError(.unknownItem))) == nil)
        #expect(try Partner(zone: zone, share: .failure(CKError(.internalError))) == Partner(id: id, name: nil))
        #expect(throws: SharingError.offline) { try Partner(zone: zone, share: .failure(CKError(.networkFailure))) }
    }
}
