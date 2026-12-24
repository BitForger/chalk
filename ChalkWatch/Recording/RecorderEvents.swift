import Foundation
import HealthKit

/// Receives HealthKit's callbacks on its background queue and passes plain values on, in order.
nonisolated final class RecorderEvents: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate, Sendable {
    enum Event: Sendable {
        case heartRate(Double), activeCalories(Double), interrupted
    }

    let stream: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation

    override init() {
        (stream, continuation) = AsyncStream.makeStream()
        super.init()
    }

    /// Call before ending the session on purpose, so that it does not count as an interruption.
    func finish() { continuation.finish() }

    func workoutSession(
        _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState, date: Date
    ) {
        if toState == .ended || toState == .stopped { continuation.yield(.interrupted) }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        continuation.yield(.interrupted)
    }

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = HKQuantityType(.heartRate)
        if collectedTypes.contains(heartRate),
           let value = workoutBuilder.statistics(for: heartRate)?.mostRecentQuantity() {
            continuation.yield(.heartRate(value.doubleValue(for: .count().unitDivided(by: .minute()))))
        }
        let energy = HKQuantityType(.activeEnergyBurned)
        if collectedTypes.contains(energy), let value = workoutBuilder.statistics(for: energy)?.sumQuantity() {
            continuation.yield(.activeCalories(value.doubleValue(for: .kilocalorie())))
        }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
