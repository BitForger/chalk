import ChalkCore
import Foundation

/// Apple Health. This version does nothing yet.
///
/// A finished workout is written exactly once, by the device in `workout.healthRecorder`.
/// This service only writes workouts whose recorder is `.phone`.
final class HealthService: WorkoutObserver {
    private let session: WorkoutSessionStore
    private let settings: AppSettings

    init(session: WorkoutSessionStore, settings: AppSettings) {
        self.session = session
        self.settings = settings
    }

    /// Writes one finished workout. The watch service calls this when the watch failed to save it,
    /// after setting the recorder back to `.phone`.
    func export(_ workout: Workout) {}
}
