import Foundation

/// A number that can be followed over time for one exercise.
public enum ExerciseMetric: String, Sendable, CaseIterable, Identifiable {
    case heaviestWeight, estimatedOneRepMax
    /// Kilograms lifted in the whole workout. The other metrics are the best single set.
    case volume
    case reps, duration, distance
    public var id: Self { self }

    func value(for sets: [LoggedSet]) -> Double? {
        let kind: RecordKind
        switch self {
        case .volume:
            let total = sets.reduce(0) { $0 + $1.volumeKilograms }
            return total > 0 ? total : nil
        case .heaviestWeight: kind = .heaviestWeight
        case .estimatedOneRepMax: kind = .estimatedOneRepMax
        case .reps: kind = .mostReps
        case .duration: kind = .longestDuration
        case .distance: kind = .longestDistance
        }
        return sets.compactMap { $0.value(for: kind) }.max()
    }
}

extension TrackingStyle {
    /// Metrics worth showing, the most useful one first.
    public var metrics: [ExerciseMetric] {
        switch self {
        case .weightAndReps: [.heaviestWeight, .estimatedOneRepMax, .volume, .reps]
        case .bodyweightReps: [.reps, .heaviestWeight, .volume]
        case .duration: [.duration]
        case .distanceAndDuration: [.distance, .duration]
        }
    }

    public var recordKinds: [RecordKind] {
        switch self {
        case .weightAndReps: [.heaviestWeight, .estimatedOneRepMax, .setVolume, .mostReps]
        case .bodyweightReps: [.mostReps, .heaviestWeight, .setVolume]
        case .duration: [.longestDuration]
        case .distanceAndDuration: [.longestDistance, .longestDuration]
        }
    }
}
