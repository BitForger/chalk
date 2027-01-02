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
    /// Recent commands with something to tell the user, usually that they could not be carried out.
    public var failures: [CommandFailure]
    /// Finished workouts that were edited or deleted, whose Health sample the watch has to bring up to date.
    public var corrections: [SampleCorrection]

    public init(
        revision: Int, workout: WorkoutSnapshot? = nil, endings: [WorkoutEnding] = [],
        applied: [UUID: Int] = [:], failures: [CommandFailure] = [],
        corrections: [SampleCorrection] = []
    ) {
        self.revision = revision
        self.workout = workout
        self.endings = endings
        self.applied = applied
        self.failures = failures
        self.corrections = corrections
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

/// What a sample written by the watch should look like now. Only the watch may be able to change its own samples.
/// It says what should be true in the end, so doing it again changes nothing.
public struct SampleCorrection: Codable, Equatable, Sendable {
    public enum Content: Codable, Equatable, Sendable {
        case deleted
        case times(start: Date, end: Date)
    }

    public var workoutID: UUID
    /// Grows with every correction. The newest one of a workout replaces the others.
    public var revision: Int
    public var content: Content

    public init(workoutID: UUID, revision: Int, content: Content) {
        self.workoutID = workoutID
        self.revision = revision
        self.content = content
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
        /// The user's rest time for this exercise. Zero means no rest.
        public var restSeconds: Double
        /// What progression advises. `nil` when there is none, or the phone is too old to send it.
        public let advice: Advice?
        public var sets: [Set] {
            didSet { sets = Self.derived(sets, advice: advice) }
        }

        public init(
            id: UUID, name: String, tracking: TrackingStyle, supersetID: UUID? = nil,
            restSeconds: Double = 0, advice: Advice? = nil, sets: [Set]
        ) {
            self.id = id
            self.name = name
            self.tracking = tracking
            self.supersetID = supersetID
            self.restSeconds = restSeconds
            self.advice = advice
            self.sets = Self.derived(sets, advice: advice)
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                id: try values.decode(UUID.self, forKey: .id), name: try values.decode(String.self, forKey: .name),
                tracking: try values.decode(TrackingStyle.self, forKey: .tracking),
                supersetID: try values.decodeIfPresent(UUID.self, forKey: .supersetID),
                restSeconds: try values.decode(Double.self, forKey: .restSeconds),
                advice: try values.decodeIfPresent(Advice.self, forKey: .advice),
                sets: try values.decode([Set].self, forKey: .sets))
        }

        /// Fills in what a set's suggestion takes from the sets above it. Done on the watch too, so ticking
        /// a set changes what the next ones suggest also while the phone is out of reach.
        private static func derived(_ sets: [Set], advice: Advice?) -> [Set] {
            var result = sets
            var above = WatchSetValues()
            var logged: [AdvisedWeight.Set] = []
            for index in result.indices {
                let set = result[index]
                if let advice, set.advised != nil, advice.hasOwnWeights != true {
                    result[index].advised?.weightKilograms = AdvisedWeight.value(
                        above: logged, advice: advice.weightKilograms, isLighter: advice.isLighter)
                }
                result[index].surroundings = .init(above: above, comesFirst: advice?.comesFirst ?? advice?.isLighter ?? false)
                logged.append(.init(
                    kind: set.kind, isCompleted: set.isCompleted, weightKilograms: set.values.weightKilograms))
                if set.kind != .warmUp { above = set.values.filled(from: above) }
            }
            return result
        }
    }

    /// What progression advises for one exercise.
    public struct Advice: Codable, Equatable, Sendable {
        /// The advised weight, before any weight logged in this workout.
        public var weightKilograms: Double?
        /// The workout is being taken easier.
        public var isLighter: Bool
        /// Whether the advice wins over an exact rep target. `nil` from an older phone: only on a lighter day.
        public var comesFirst: Bool?
        /// Whether each set keeps its own weight, whatever was logged above it.
        public var hasOwnWeights: Bool?
        /// Why, in a sentence.
        public var message: String?

        public init(
            weightKilograms: Double? = nil, isLighter: Bool = false, comesFirst: Bool? = nil, hasOwnWeights: Bool? = nil,
            message: String? = nil
        ) {
            self.weightKilograms = weightKilograms
            self.isLighter = isLighter
            self.comesFirst = comesFirst
            self.hasOwnWeights = hasOwnWeights
            self.message = message
        }
    }

    public struct Set: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var kind: SetKind
        public var values: WatchSetValues
        /// The matching set from the last time.
        public var previous: WatchSetValues?
        /// What is advised for a working set.
        public var advised: WatchSetValues?
        public var targetRepsLower: Int?
        public var targetRepsUpper: Int?
        public var isCompleted: Bool
        /// Set by the exercise. Not sent.
        fileprivate var surroundings = Surroundings()

        fileprivate struct Surroundings: Equatable, Sendable {
            /// The nearest values above, warm-ups aside.
            var above = WatchSetValues()
            var comesFirst = false
        }

        private enum CodingKeys: String, CodingKey {
            case id, kind, values, previous, advised, targetRepsLower, targetRepsUpper, isCompleted
        }

        public init(
            id: UUID, kind: SetKind = .working, values: WatchSetValues = WatchSetValues(), previous: WatchSetValues? = nil,
            advised: WatchSetValues? = nil, targetRepsLower: Int? = nil, targetRepsUpper: Int? = nil, isCompleted: Bool = false
        ) {
            self.id = id
            self.kind = kind
            self.values = values
            self.previous = previous
            self.advised = advised
            self.targetRepsLower = targetRepsLower
            self.targetRepsUpper = targetRepsUpper
            self.isCompleted = isCompleted
        }

        /// What to show before the user changes anything, in the same order as on the phone: logged values,
        /// an exact rep target, the advice, then last time. Without a last time, the set above and
        /// then the target. On a lighter day, for numbers typed in the routine, and when it asks for more, the advice comes
        /// before the exact target.
        public var suggested: WatchSetValues {
            guard !isCompleted else { return values }
            let advised = advised ?? WatchSetValues()
            var result = values
            if surroundings.comesFirst { result = result.filled(from: advised) }
            if let reps = targetRepsLower, reps == targetRepsUpper {
                result = result.filled(from: WatchSetValues(reps: max(reps, advised.reps ?? 0)))
            }
            result = result.filled(from: advised)
            if let previous { return result.filled(from: previous) }
            return result
                .filled(from: surroundings.above)
                .filled(from: WatchSetValues(reps: targetRepsLower ?? targetRepsUpper))
        }
    }

    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var units: DisplayUnits
    public var savesToHealth: Bool
    public var recorder: HealthRecorder
    /// Whether completing a set starts the rest.
    public var startsRest: Bool
    public var rest: Rest?
    /// Whether the workout is being taken easier. `nil` when that cannot be chosen: the workout is not from
    /// a plan, or the phone is too old to understand the command.
    public var isLighter: Bool?
    public var exercises: [Exercise]

    public init(
        id: UUID, title: String, startedAt: Date, units: DisplayUnits, savesToHealth: Bool = false,
        recorder: HealthRecorder = .phone, startsRest: Bool = true, rest: Rest? = nil,
        isLighter: Bool? = nil, exercises: [Exercise]
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.units = units
        self.savesToHealth = savesToHealth
        self.recorder = recorder
        self.startsRest = startsRest
        self.rest = rest
        self.isLighter = isLighter
        self.exercises = exercises
    }
}
