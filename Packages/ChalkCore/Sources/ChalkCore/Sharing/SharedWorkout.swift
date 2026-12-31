import Foundation

/// What a training partner sees of one finished workout.
///
/// Only what is listed here ever leaves the device for a partner. Never add notes, effort (RPE), anything from
/// Apple Health, the body weight, or whether the workout was made lighter or shorter: a lighter day can be
/// suggested from the menstrual cycle.
///
/// Partners may run an older or newer Chalk. New fields must be optional. Raise `currentVersion` only when an
/// older Chalk would show something wrong without them.
public struct SharedWorkout: Codable, Equatable, Sendable, Identifiable {
    public static let currentVersion = 1

    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var endedAt: Date
    public var exercises: [Exercise]

    public struct Exercise: Codable, Equatable, Sendable {
        /// From the built-in catalog, or of a custom exercise the partner does not have.
        public var exerciseID: String
        public var name: String
        public var trackingRaw: String
        public var primaryMusclesRaw: [String]
        /// Neighbouring exercises with the same value form a superset.
        public var supersetID: UUID?
        /// Completed sets only.
        public var sets: [Set]

        public init(
            exerciseID: String, name: String, trackingRaw: String, primaryMusclesRaw: [String],
            supersetID: UUID? = nil, sets: [Set]
        ) {
            self.exerciseID = exerciseID
            self.name = name
            self.trackingRaw = trackingRaw
            self.primaryMusclesRaw = primaryMusclesRaw
            self.supersetID = supersetID
            self.sets = sets
        }
    }

    public struct Set: Codable, Equatable, Sendable {
        public var kindRaw: String
        public var weightKilograms: Double?
        public var reps: Int?
        public var durationSeconds: Double?
        public var distanceMeters: Double?

        public init(
            kindRaw: String, weightKilograms: Double? = nil, reps: Int? = nil,
            durationSeconds: Double? = nil, distanceMeters: Double? = nil
        ) {
            self.kindRaw = kindRaw
            self.weightKilograms = weightKilograms
            self.reps = reps
            self.durationSeconds = durationSeconds
            self.distanceMeters = distanceMeters
        }
    }

    public init(id: UUID, title: String, startedAt: Date, endedAt: Date, exercises: [Exercise]) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.exercises = exercises
    }
}

/// A workout ready to be uploaded.
public struct SharedCopy: Equatable, Sendable, Identifiable {
    public let id: UUID
    /// The `SharedWorkout` as JSON. The same workout always gives the same bytes.
    public let data: Data
    /// Changes whenever `data` does.
    public let digest: String

    public init(id: UUID, data: Data, digest: String) {
        self.id = id
        self.data = data
        self.digest = digest
    }
}
