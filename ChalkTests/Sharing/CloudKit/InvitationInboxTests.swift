import Testing
@testable import Chalk

@MainActor @Suite struct InvitationInboxTests {
    let inbox = InvitationInbox()

    func invitation(from name: String) -> SharingInvitation {
        .sample(Partner(id: .init(zoneName: "zone", ownerName: name), name: name))
    }

    func name(of invitation: SharingInvitation?) -> String? {
        if case .sample(let partner) = invitation { partner.name } else { nil }
    }

    @Test func keepsAnInvitationUntilItIsTaken() {
        #expect(inbox.pending == nil && inbox.take() == nil)
        inbox.pending = invitation(from: "Ana")
        #expect(name(of: inbox.pending) == "Ana")
        #expect(name(of: inbox.take()) == "Ana")
        #expect(inbox.pending == nil && inbox.take() == nil)
    }

    @Test func theNewestCounts() {
        inbox.pending = invitation(from: "Ana")
        inbox.pending = invitation(from: "Ben")
        #expect(name(of: inbox.take()) == "Ben")
    }
}
