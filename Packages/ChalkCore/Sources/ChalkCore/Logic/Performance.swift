import Foundation

public enum OneRepMax {
    /// Estimated one-rep max in kilograms, using the Epley formula.
    /// Returns `nil` above 12 reps, where the estimate stops being useful.
    public static func estimate(weightKilograms: Double, reps: Int) -> Double? {
        guard weightKilograms > 0, (1...12).contains(reps) else { return nil }
        return reps == 1 ? weightKilograms : weightKilograms * (1 + Double(reps) / 30)
    }
}

public enum RecordKind: String, Sendable, CaseIterable {
    case heaviestWeight, estimatedOneRepMax, setVolume, mostReps, longestDuration, longestDistance
}

/// The best values reached for one exercise. Warm-ups and unfinished sets never count.
public struct ExerciseRecords: Equatable, Sendable {
    public private(set) var values: [RecordKind: Double] = [:]

    public init() {}

    @MainActor
    public init(sets: some Sequence<WorkoutSet>) {
        for set in sets { include(set) }
    }

    public subscript(kind: RecordKind) -> Double? { values[kind] }

    @MainActor
    public mutating func include(_ set: WorkoutSet) {
        for (kind, value) in Self.values(of: set) where value > values[kind] ?? 0 {
            values[kind] = value
        }
    }

    /// Records `set` would break. Empty when there is nothing earlier to beat.
    @MainActor
    public func broken(by set: WorkoutSet) -> [RecordKind] {
        guard !values.isEmpty else { return [] }
        let new = Self.values(of: set)
        return RecordKind.allCases.filter { kind in
            guard let value = new[kind], let best = values[kind] else { return false }
            return value > best + 0.0001 // ignore rounding from pound conversions
        }
    }

    @MainActor
    private static func values(of set: WorkoutSet) -> [RecordKind: Double] {
        guard set.isCompleted, set.kind != .warmUp else { return [:] }
        var result: [RecordKind: Double] = [:]
        if let weight = set.weightKilograms, let reps = set.reps, weight > 0, reps > 0 {
            result[.heaviestWeight] = weight
            result[.estimatedOneRepMax] = OneRepMax.estimate(weightKilograms: weight, reps: reps)
            result[.setVolume] = set.volumeKilograms
        }
        if let reps = set.reps, reps > 0 { result[.mostReps] = Double(reps) }
        if let duration = set.durationSeconds, duration > 0 { result[.longestDuration] = duration }
        if let distance = set.distanceMeters, distance > 0 { result[.longestDistance] = distance }
        return result
    }
}

extension ChalkSchemaV1.Workout {
    /// Total kilograms lifted in completed sets, without warm-ups.
    public var totalVolumeKilograms: Double {
        completedSets.lazy.filter { $0.kind != .warmUp }.reduce(0) { $0 + $1.volumeKilograms }
    }
}
