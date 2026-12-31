import Observation

/// Keeps an invitation the user opened until the app can show it, for example after onboarding.
/// iOS hands it over only once, and possibly before there is a screen.
@Observable
final class InvitationInbox {
    static let shared = InvitationInbox()

    /// The newest one. An earlier one can be opened again from its message.
    var pending: SharingInvitation?

    /// Returns the invitation and removes it, so that it is shown once.
    func take() -> SharingInvitation? {
        defer { pending = nil }
        return pending
    }
}
