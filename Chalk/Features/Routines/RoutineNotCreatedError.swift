import Foundation

/// Shown instead of `SaveError` for a new routine, which is not kept for later when saving fails.
struct RoutineNotCreatedError: LocalizedError {
    var errorDescription: String? {
        String(localized: "The routine couldn’t be saved. Check that your device has free storage, then try again.")
    }
}
