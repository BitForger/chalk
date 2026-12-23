import ChalkCore
import Foundation

/// The phone's side of the Apple Watch connection. This version does nothing yet.
///
/// When the watch starts recording a workout, set its recorder to `.watch` so the phone does not
/// also write it to Health. If the watch then fails, set it back and call `health.export`.
final class WatchService: WorkoutObserver {
    private let session: WorkoutSessionStore
    private let library: ExerciseLibrary
    private let restTimer: RestTimer
    private let settings: AppSettings
    private let health: HealthService

    init(
        session: WorkoutSessionStore, library: ExerciseLibrary, restTimer: RestTimer,
        settings: AppSettings, health: HealthService
    ) {
        self.session = session
        self.library = library
        self.restTimer = restTimer
        self.settings = settings
        self.health = health
    }
}
