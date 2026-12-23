import ChalkCore
import Foundation

/// Keeps the Live Activity and widgets in step with the workout. This version does nothing yet.
final class LiveActivityService: WorkoutObserver {
    private let session: WorkoutSessionStore
    private let restTimer: RestTimer
    private let settings: AppSettings

    init(session: WorkoutSessionStore, restTimer: RestTimer, settings: AppSettings) {
        self.session = session
        self.restTimer = restTimer
        self.settings = settings
    }
}
