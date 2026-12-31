import ChalkCore
import SwiftUI

/// Sharing one's own workouts, and the partners whose workouts one follows. Settings pushes it.
struct TrainingPartnersView: View {
    @Environment(AppModel.self) private var app
    @State private var invitation: OpenInvitation?
    /// Shown once the sheet has closed, because an alert cannot open over it.
    @State private var invitationError: (any Error)?
    @State private var isWorking = false
    @State private var error: (any Error)?

    private struct OpenInvitation: Identifiable {
        let id = UUID()
        let share: OwnShare
    }

    var body: some View {
        Form {
            ShareWorkoutsSections(
                sharing: app.sharing, onInvite: invite, onShareHere: { run { _ = try await app.sharing.start() } },
                onStop: stop)
                .disabled(isWorking)
            FollowingSection(following: app.following)
        }
        .refreshable {
            await app.sharing.refresh()
            await app.following.refresh(force: true)
        }
        .task {
            await app.sharing.refresh()
            await app.following.refresh()
        }
        // It is at the top of this screen, so now the user has seen it.
        .onDisappear { app.sharing.forgetEnding() }
        .navigationTitle("Training Partners")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isWorking { ToolbarItem(placement: .topBarTrailing) { ProgressView() } }
        }
        .sheet(item: $invitation, onDismiss: showInvitationError) { invitation in
            InviteSheet(share: invitation.share) {
                Task { await app.sharing.refresh() }
            } onStop: {
                self.invitation = nil
                stop()
            } onFail: { error in
                invitationError = error
                self.invitation = nil
            }
            .ignoresSafeArea()
        }
        .errorAlert($error)
    }

    /// Turns sharing on first if it is off.
    private func invite() { run { invitation = OpenInvitation(share: try await app.sharing.start()) } }

    private func stop() { run { try await app.sharing.stop() } }

    private func run(_ action: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            do { try await action() } catch { self.error = error }
            isWorking = false
        }
    }

    private func showInvitationError() {
        error = invitationError
        invitationError = nil
    }
}

/// Partners the user follows, or how to get invited.
private struct FollowingSection: View {
    let following: FollowingService

    var body: some View {
        Section {
            ForEach(following.partners) { partner in
                NavigationLink { PartnerPage(id: partner.id) } label: { PartnerRow(partner: partner) }
            }
            if following.partners.isEmpty {
                Text("You aren’t following anyone.").foregroundStyle(.secondary)
            } else if let error = following.lastError {
                Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Following")
        } footer: {
            if following.partners.isEmpty {
                Text("To see someone’s workouts, ask them to invite you from this screen in their Chalk. Then open their invitation on this device.")
            } else {
                Text("You can also open their workouts from History.")
            }
        }
    }
}

/// A partner's workouts where there is no second column.
private struct PartnerPage: View {
    let id: Partner.ID
    @State private var selection: PartnerWorkout.ID?

    var body: some View { PartnerWorkoutsView(id: id, selection: $selection, showsWorkoutBeside: false) }
}

#Preview(traits: .sampleData) {
    NavigationStack { TrainingPartnersView() }.confirmationHost()
}
