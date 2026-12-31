import Foundation

nonisolated extension SharingError {
    /// For errors that do not come from iCloud, such as a full disk.
    init(_ error: any Error) {
        self = error as? SharingError ?? .failed(code: (error as NSError).code)
    }
}

nonisolated extension SharingError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noAccount:
            String(localized: "Sign in to iCloud in the Settings app and allow Chalk to use it, then try again.")
        case .restricted:
            String(localized: "iCloud isn’t allowed on this device. Check the restrictions in Screen Time.")
        case .offline:
            String(localized: "Chalk can’t reach iCloud. Check your internet connection, then try again.")
        case .busy:
            String(localized: "iCloud is busy right now. Try again in a few minutes.")
        case .storageFull:
            String(localized: "Your iCloud storage is full. Free up some space, then try again.")
        case .notShared:
            String(localized: "Your workouts are no longer shared. Turn sharing on again to continue.")
        case .otherAccount:
            String(localized: "You’re signed in to another iCloud account now, so sharing is off here. Partners can still see the workouts in your earlier account. To end that, sign in to it again and choose Stop Sharing.")
        case .accessRemoved:
            String(localized: "These workouts are no longer shared with you. Ask your training partner for a new invitation.")
        case .ownInvitation:
            String(localized: "This is your own invitation. Send it to the person who should see your workouts.")
        case .failed(let code):
            String(localized: "Something went wrong with iCloud. Try again later. (Error \(code))")
        }
    }
}
