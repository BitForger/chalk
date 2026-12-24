import Foundation

/// A finished workout copied out of the store, so statistics can be calculated away from the main thread.
/// Only completed sets that are not warm-ups are included.
public struct LoggedWorkout: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var startedAt: Date
    public var duration: TimeInterval
    public var exercises: [LoggedExercise]

    public init(
        id: UUID = UUID(), title: String = "", startedAt: Date, duration: TimeInterval = 0,
        exercises: [LoggedExercise] = []
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.duration = duration
        self.exercises = exercises
    }

    public var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }

    public var volumeKilograms: Double {
        exercises.reduce(0) { $0 + $1.sets.reduce(0) { $0 + $1.volumeKilograms } }
    }
}

/// One exercise within a `LoggedWorkout`.
public struct LoggedExercise: Hashable, Sendable {
    public var exerciseID: String
    /// The name when it was logged.
    public var name: String
    public var sets: [LoggedSet]

    public init(exerciseID: String, name: String = "", sets: [LoggedSet] = []) {
        self.exerciseID = exerciseID
        self.name = name
        self.sets = sets
    }
}

/// The numbers of one completed set.
public struct LoggedSet: Hashable, Sendable {
    public var weightKilograms: Double?
    public var reps: Int?
    public var durationSeconds: Double?
    public var distanceMeters: Double?

    public init(
        weightKilograms: Double? = nil, reps: Int? = nil,
        durationSeconds: Double? = nil, distanceMeters: Double? = nil
    ) {
        self.weightKilograms = weightKilograms
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
    }

    public var volumeKilograms: Double { (weightKilograms ?? 0) * Double(reps ?? 0) }

    /// The value of this set for a record, or `nil` when it has none. Matches `ExerciseRecords`.
    public func value(for kind: RecordKind) -> Double? {
        let value: Double? = switch kind {
        case .heaviestWeight: (reps ?? 0) > 0 ? weightKilograms : nil
        case .estimatedOneRepMax:
            OneRepMax.estimate(weightKilograms: weightKilograms ?? 0, reps: reps ?? 0)
        case .setVolume: volumeKilograms
        case .mostReps: reps.map(Double.init)
        case .longestDuration: durationSeconds
        case .longestDistance: distanceMeters
        }
        return value.flatMap { $0 > 0 ? $0 : nil }
    }
}
