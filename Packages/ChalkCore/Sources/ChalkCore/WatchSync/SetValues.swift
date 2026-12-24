import Foundation

/// The numbers of one set. Weight is always kilograms.
public struct SetValues: Codable, Hashable, Sendable {
    public var weightKilograms: Double?
    public var reps: Int?
    public var durationSeconds: Double?
    public var distanceMeters: Double?

    public init(
        weightKilograms: Double? = nil, reps: Int? = nil, durationSeconds: Double? = nil, distanceMeters: Double? = nil
    ) {
        self.weightKilograms = weightKilograms
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
    }

    /// These values, with gaps filled from `other`.
    public func filled(from other: SetValues) -> SetValues {
        SetValues(
            weightKilograms: weightKilograms ?? other.weightKilograms, reps: reps ?? other.reps,
            durationSeconds: durationSeconds ?? other.durationSeconds,
            distanceMeters: distanceMeters ?? other.distanceMeters)
    }
}

/// An edit made on the watch, with the values it started from.
public struct SetChange: Codable, Hashable, Sendable {
    public var from: SetValues
    public var to: SetValues

    public init(from: SetValues, to: SetValues) {
        self.from = from
        self.to = to
    }

    /// Applies only the fields that were edited, and only where nobody changed them in the meantime.
    /// Applying the same change twice gives the same result.
    public func applied(to current: SetValues) -> SetValues {
        func merge<Value: Equatable>(_ field: KeyPath<SetValues, Value?>) -> Value? {
            current[keyPath: field] == from[keyPath: field] ? to[keyPath: field] : current[keyPath: field]
        }
        return SetValues(
            weightKilograms: merge(\.weightKilograms), reps: merge(\.reps),
            durationSeconds: merge(\.durationSeconds), distanceMeters: merge(\.distanceMeters))
    }
}
