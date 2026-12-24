import ChalkCore
import Foundation

extension ExerciseMetric {
    var name: String {
        switch self {
        case .heaviestWeight: String(localized: "Heaviest Weight")
        case .estimatedOneRepMax: String(localized: "Estimated 1RM")
        case .volume: String(localized: "Workout Volume")
        case .reps: String(localized: "Most Reps")
        case .duration: String(localized: "Longest Time")
        case .distance: String(localized: "Longest Distance")
        }
    }

    var quantity: Quantity.Kind {
        switch self {
        case .heaviestWeight: .weight
        case .estimatedOneRepMax: .estimatedWeight
        case .volume: .volume
        case .reps: .reps
        case .duration: .duration
        case .distance: .distance
        }
    }
}

extension RecordKind {
    var name: String {
        switch self {
        case .heaviestWeight: String(localized: "Heaviest Weight")
        case .estimatedOneRepMax: String(localized: "Estimated 1RM")
        case .setVolume: String(localized: "Best Set Volume")
        case .mostReps: String(localized: "Most Reps")
        case .longestDuration: String(localized: "Longest Time")
        case .longestDistance: String(localized: "Longest Distance")
        }
    }

    var quantity: Quantity.Kind {
        switch self {
        case .heaviestWeight: .weight
        case .estimatedOneRepMax: .estimatedWeight
        case .setVolume: .volume
        case .mostReps: .reps
        case .longestDuration: .duration
        case .longestDistance: .distance
        }
    }
}

extension ProgressRange {
    /// Short, for a segmented control.
    var name: String {
        switch self {
        case .threeMonths: String(localized: "3M")
        case .sixMonths: String(localized: "6M")
        case .year: String(localized: "1Y")
        case .all: String(localized: "All")
        }
    }

    var spokenName: String {
        switch self {
        case .threeMonths: String(localized: "3 months")
        case .sixMonths: String(localized: "6 months")
        case .year: String(localized: "1 year")
        case .all: String(localized: "All time")
        }
    }
}

extension LoggedSet {
    /// `100 kg × 5`, `12 reps`, `5 km in 25:00`.
    func summary(weightUnit: WeightUnit) -> String {
        if let reps, reps > 0 {
            guard let weightKilograms, weightKilograms > 0 else { return reps.inflected(.rep) }
            return "\(Quantity(kind: .weight, weightUnit: weightUnit).string(weightKilograms)) × \(reps)"
        }
        let distance = distanceMeters.flatMap { $0 > 0 ? Quantity(kind: .distance, weightUnit: weightUnit).string($0) : nil }
        let time = durationSeconds.flatMap { $0 > 0 ? $0.clock : nil }
        return switch (distance, time) {
        case let (distance?, time?): String(localized: "\(distance) in \(time)")
        case let (value?, nil), let (nil, value?): value
        case (nil, nil): String(localized: "Completed")
        }
    }
}
