import Foundation

/// One adjustable number of a set.
public enum SetField: String, Hashable, Sendable, Identifiable {
    case weight, reps, duration, distance
    public var id: Self { self }
}

/// How the user reads numbers. The watch cannot see the phone's settings, so the phone sends this along.
public struct DisplayUnits: Codable, Hashable, Sendable {
    public var weight: WeightUnit
    public var usesMiles: Bool

    public init(weight: WeightUnit, usesMiles: Bool) {
        self.weight = weight
        self.usesMiles = usesMiles
    }

    public var metersPerDistanceUnit: Double { usesMiles ? 1609.344 : 1000 }
}

extension TrackingStyle {
    /// The numbers to show, most important last, next to the button that completes the set.
    public var fields: [SetField] {
        switch self {
        case .weightAndReps, .bodyweightReps: [.weight, .reps]
        case .duration: [.duration]
        case .distanceAndDuration: [.distance, .duration]
        }
    }
}

extension WatchSetValues {
    /// Whether there is enough here to log a set.
    public func isLoggable(as tracking: TrackingStyle) -> Bool {
        switch tracking {
        case .weightAndReps, .bodyweightReps: (reps ?? 0) > 0
        case .duration: (durationSeconds ?? 0) > 0
        case .distanceAndDuration: (durationSeconds ?? 0) > 0 || (distanceMeters ?? 0) > 0
        }
    }

    /// Moves one number by Digital Crown clicks. It lands on round values in the user's unit, never below zero.
    public mutating func adjust(_ field: SetField, by clicks: Int, units: DisplayUnits) {
        guard clicks != 0 else { return }
        switch field {
        case .weight:
            let value = units.weight.value(fromKilograms: weightKilograms ?? 0)
            let step = units.weight == .kilograms ? 0.5 : 1
            weightKilograms = units.weight.kilograms(from: Self.step(value, by: clicks, step: step))
        case .reps:
            reps = max(0, (reps ?? 0) + clicks)
        case .duration:
            durationSeconds = Self.step(durationSeconds ?? 0, by: clicks, step: 5)
        case .distance:
            let meters = units.metersPerDistanceUnit
            distanceMeters = Self.step((distanceMeters ?? 0) / meters, by: clicks, step: 0.1) * meters
        }
    }

    /// From 61.25 one click up is 61.5 and one click down is 61.
    private static func step(_ value: Double, by clicks: Int, step: Double) -> Double {
        let position = value / step
        let nearest = position.rounded()
        let isRound = abs(position - nearest) < 1e-6
        let start = isRound ? nearest : clicks > 0 ? position.rounded(.down) : position.rounded(.up)
        // Dividing by a whole number keeps 0.3 from becoming 0.30000000000000004.
        return max(0, (start + Double(clicks)) / (1 / step))
    }
}
