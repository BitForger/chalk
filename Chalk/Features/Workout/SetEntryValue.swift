import ChalkCore

/// One number a set can record.
enum SetEntryValue: Hashable {
    case weight, reps, duration, distance

    static func shown(for style: TrackingStyle) -> [SetEntryValue] {
        switch style {
        case .weightAndReps, .bodyweightReps: [.weight, .reps]
        case .duration: [.duration]
        case .distanceAndDuration: [.distance, .duration]
        }
    }

    /// The number as stored: kilograms, repetitions, seconds or metres.
    func stored(in set: WorkoutSet) -> Double? {
        switch self {
        case .weight: set.weightKilograms
        case .reps: set.reps.map(Double.init)
        case .duration: set.durationSeconds
        case .distance: set.distanceMeters
        }
    }

    func store(_ number: Double?, in set: WorkoutSet) {
        switch self {
        case .weight: set.weightKilograms = number
        case .reps: set.reps = number.map { Int($0) }
        case .duration: set.durationSeconds = number
        case .distance: set.distanceMeters = number
        }
    }
}
