import Foundation

/// The phone's complete current state for the watch.
public struct WatchState: Codable, Equatable, Sendable {
    /// Always grows. The watch ignores a state that is not newer than the one it has.
    public var revision: Int
    /// The active workout, or `nil` when there is none.
    public var workout: WorkoutSnapshot?
    /// How recent workouts ended, so the watch knows whether to save or drop its recording.
    public var endings: [WorkoutEnding]
    /// The last command handled from each watch.
    public var applied: [UUID: Int]
    /// Recent commands that could not be carried out.
    public var failures: [CommandFailure]

    public init(
        revision: Int, workout: WorkoutSnapshot? = nil, endings: [WorkoutEnding] = [],
        applied: [UUID: Int] = [:], failures: [CommandFailure] = []
    ) {
        self.revision = revision
        self.workout = workout
        self.endings = endings
        self.applied = applied
        self.failures = failures
    }

    public func ending(of id: UUID) -> WorkoutEnding? { endings.first { $0.workoutID == id } }
}

public struct WorkoutEnding: Codable, Equatable, Sendable {
    public enum Result: Codable, Equatable, Sendable {
        case discarded
        case finished(at: Date, recorder: HealthRecorder, healthKitID: UUID?)
    }

    public var workoutID: UUID
    public var result: Result

    public init(workoutID: UUID, result: Result) {
        self.workoutID = workoutID
        self.result = result
    }
}

public struct CommandFailure: Codable, Equatable, Sendable {
    public var id: WatchCommand.ID
    public var message: String

    public init(id: WatchCommand.ID, message: String) {
        self.id = id
        self.message = message
    }
}

public struct WorkoutSnapshot: Codable, Equatable, Sendable, Identifiable {
    public struct Rest: Codable, Equatable, Sendable {
        public var end: Date
        public var duration: TimeInterval

        public init(end: Date, duration: TimeInterval) {
            self.end = end
            self.duration = duration
        }
    }

    public struct Exercise: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var tracking: TrackingStyle
        public var supersetID: UUID?
        /// Rest to start after each set. `nil` when rest does not start by itself.
        public var restSeconds: Double?
        public var sets: [Set]

        public init(
            id: UUID, name: String, tracking: TrackingStyle, supersetID: UUID? = nil,
            restSeconds: Double? = nil, sets: [Set]
        ) {
            self.id = id
            self.name = name
            self.tracking = tracking
            self.supersetID = supersetID
            self.restSeconds = restSeconds
            self.sets = sets
        }
    }

    public struct Set: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var kind: SetKind
        public var values: SetValues
        /// The matching set from the last time.
        public var previous: SetValues?
        public var targetRepsLower: Int?
        public var targetRepsUpper: Int?
        public var isCompleted: Bool

        public init(
            id: UUID, kind: SetKind = .working, values: SetValues = SetValues(), previous: SetValues? = nil,
            targetRepsLower: Int? = nil, targetRepsUpper: Int? = nil, isCompleted: Bool = false
        ) {
            self.id = id
            self.kind = kind
            self.values = values
            self.previous = previous
            self.targetRepsLower = targetRepsLower
            self.targetRepsUpper = targetRepsUpper
            self.isCompleted = isCompleted
        }

        /// What to show before the user changes anything: logged values, then last time, then the target.
        public var suggested: SetValues {
            guard !isCompleted else { return values }
            return values
                .filled(from: previous ?? SetValues())
                .filled(from: SetValues(reps: targetRepsLower ?? targetRepsUpper))
        }
    }

    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var units: DisplayUnits
    public var savesToHealth: Bool
    public var recorder: HealthRecorder
    public var rest: Rest?
    public var exercises: [Exercise]

    public init(
        id: UUID, title: String, startedAt: Date, units: DisplayUnits, savesToHealth: Bool = false,
        recorder: HealthRecorder = .phone, rest: Rest? = nil, exercises: [Exercise]
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.units = units
        self.savesToHealth = savesToHealth
        self.recorder = recorder
        self.rest = rest
        self.exercises = exercises
    }
}
