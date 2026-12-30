import CloudKit
import Foundation

nonisolated extension OwnShare {
    init(_ share: CKShare) {
        let others = share.participants.filter { $0.role != .owner && $0.acceptanceStatus != .removed }
        self.init(participants: others.map(Participant.init), share: share)
    }
}

private nonisolated extension OwnShare.Participant {
    init(_ participant: CKShare.Participant) {
        // Until someone accepts, iCloud may know only the address the user invited.
        let invited = participant.userIdentity.lookupInfo
        self.init(
            id: participant.participantID,
            name: participant.userIdentity.name ?? invited?.emailAddress ?? invited?.phoneNumber,
            hasAccepted: participant.acceptanceStatus == .accepted)
    }
}

nonisolated extension Partner {
    /// `nil` when the share is gone since the zones were listed. Without its name when only the share cannot be read.
    init?(zone: CKRecordZone.ID, share: Result<CKRecord, any Error>?) throws {
        var name: String?
        do {
            name = (try share?.get() as? CKShare)?.owner.userIdentity.name
        } catch {
            switch SharingError.mapped(error, zone: .partner) {
            case SharingError.accessRemoved: return nil
            case SharingError.failed: break
            case let error: throw error
            }
        }
        self.init(id: ID(zoneName: zone.zoneName, ownerName: zone.ownerName), name: name)
    }
}

nonisolated extension Partner.ID {
    var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }
}

private nonisolated extension CKUserIdentity {
    var name: String? {
        guard let name = nameComponents?.formatted(), !name.isEmpty else { return nil }
        return name
    }
}
