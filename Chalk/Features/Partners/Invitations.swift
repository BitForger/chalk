import ChalkCore
import CloudKit
import SwiftUI

extension View {
    /// Accepts invitations the user opened and shows the partner's workouts, but never over a workout.
    /// Also says when a partner no longer shares. Put it on the tabs.
    func receivesInvitations() -> some View { modifier(ReceivesInvitations()) }

    /// Says once when workouts of a partner are no longer shared with the user.
    func tellsOfFormerPartners(isAllowed: Bool = true) -> some View {
        modifier(TellsOfFormerPartners(isAllowed: isAllowed))
    }
}

private struct ReceivesInvitations: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @State private var accepting = 0
    /// The partner to show next.
    @State private var invited: Partner.ID?
    @State private var canOpen = false
    @State private var error: (any Error)?
    @State private var canShowError = false

    func body(content: Content) -> some View {
        let hasInvitation = settings.hasFinishedOnboarding && InvitationInbox.shared.pending != nil
        let isAlertAllowed = settings.hasFinishedOnboarding && !router.isWorkoutOpen
        content
            .overlay {
                if accepting > 0, !router.isWorkoutOpen {
                    ProgressView("Opening Invitation…")
                        .padding(20)
                        .background(.regularMaterial, in: .rect(cornerRadius: 16))
                }
            }
            .onChange(of: hasInvitation, initial: true) { if hasInvitation { accept() } }
            // Opening a partner takes the place of an open workout, and with it would go the sheet to edit that.
            .whenUncovered(isWaiting: invited != nil && !router.isWorkoutOpen, $canOpen)
            .onChange(of: canOpen) {
                guard canOpen, let invited else { return }
                router.open(.partner(invited))
                self.invited = nil
            }
            .whenUncovered(isWaiting: isAlertAllowed && error != nil, $canShowError)
            .errorAlert(Binding(get: { canShowError ? error : nil }, set: { error = $0 }))
            .tellsOfFormerPartners(isAllowed: isAlertAllowed)
            #if DEBUG
            .task { InvitationSample.open() }
            #endif
    }

    private func accept() {
        guard let invitation = InvitationInbox.shared.take() else { return }
        if !router.isWorkoutOpen { router.isSettingsOpen = false }
        accepting += 1
        Task {
            defer { accepting -= 1 }
            do {
                let known = Set(app.following.partners.map(\.id))
                try await app.following.accept(invitation)
                let partners = app.following.partners.map(\.id)
                // The one from the invitation, or whoever is new.
                if let partner = partners.first(where: { $0 == invitation.partnerID })
                    ?? partners.first(where: { !known.contains($0) }) {
                    if !router.isWorkoutOpen { invited = partner }
                } else {
                    error = app.following.lastError
                }
            } catch {
                self.error = error
            }
        }
    }
}

private struct TellsOfFormerPartners: ViewModifier {
    let isAllowed: Bool

    @Environment(AppModel.self) private var app
    @State private var canShow = false

    func body(content: Content) -> some View {
        let names = app.following.formerPartners.map { $0.name ?? String(localized: "a training partner") }
        content
            .whenUncovered(isWaiting: isAllowed && !names.isEmpty, $canShow)
            .alert(
                "Workouts No Longer Shared",
                isPresented: Binding(
                    get: { canShow && !names.isEmpty },
                    set: { if !$0 { app.following.forgetFormerPartners() } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("You can no longer see workouts from \(names.formatted(.list(type: .and))). They have been removed from Chalk.")
            }
    }
}

private extension SharingInvitation {
    var partnerID: Partner.ID {
        switch self {
        case .cloudKit(let metadata):
            let zone = metadata.share.recordID.zoneID
            return Partner.ID(zoneName: zone.zoneName, ownerName: zone.ownerName)
        #if DEBUG
        case .sample(let partner): return partner.id
        #endif
        }
    }
}

#if DEBUG
/// For UI tests, which cannot open a real invitation. `-invitation-sample`, together with `-sharing-sample`, opens one
/// from a second partner.
private enum InvitationSample {
    private static var isOpened = false

    static func open() {
        guard ProcessInfo.processInfo.arguments.contains("-invitation-sample"), !isOpened else { return }
        isOpened = true
        InvitationInbox.shared.pending = .sample(
            Partner(id: .init(zoneName: "Sample", ownerName: "robin"), name: "Robin"))
    }
}
#endif
