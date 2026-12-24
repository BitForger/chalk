import Foundation

/// Decides on the phone which device writes a workout to Health, so that exactly one sample remains.
///
/// The phone is responsible until the watch confirms it is recording. If the phone takes the job back,
/// it never returns to the watch after the workout has ended, and a watch that answers late deletes its sample.
public enum HealthHandoff {
    public enum Event: Equatable, Sendable {
        case started, failed, saved(UUID)
        /// The watch did not answer in time.
        case timedOut
    }

    public enum Decision: Equatable, Sendable {
        case nothing
        case giveToWatch
        case takeBack
        /// Take back and write the workout from the phone.
        case takeBackAndExport
        case store(UUID)
    }

    /// How long the phone waits for the watch to save a finished workout.
    public static let patience: TimeInterval = 5 * 60

    public static func decide(
        _ event: Event, isActive: Bool, recorder: HealthRecorder, healthKitID: UUID?, savesToHealth: Bool
    ) -> Decision {
        switch event {
        case .started:
            return isActive && recorder == .phone && savesToHealth ? .giveToWatch : .nothing
        case .saved(let id) where !isActive:
            return recorder == .watch && healthKitID == nil ? .store(id) : .nothing
        case .failed, .timedOut, .saved:
            guard recorder == .watch, healthKitID == nil else { return .nothing }
            // Saved while still active: the phone refused to end the workout, so the sample is incomplete.
            return isActive ? .takeBack : .takeBackAndExport
        }
    }
}
