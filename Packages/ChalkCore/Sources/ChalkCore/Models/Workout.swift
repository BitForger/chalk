import Foundation
import SwiftData

/// Which device writes a finished workout to Apple Health. Exactly one of them does.
public enum HealthRecorder: String, Codable, Sendable {
    case phone, watch
}

/// What a set is for. Only `warmUp` sets are left out of volume and records.
public enum SetKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case working, warmUp, drop, failure
    public var id: Self { self }
}

extension ChalkSchemaV5 {
    @Model
    public final class Workout {
        public var id: UUID = UUID()
        public var title: String = ""
        public var notes: String = ""
        public var startedAt: Date = Date.now
        /// `nil` while the workout is in progress.
        public var endedAt: Date?
        /// The routine this workout was started from. Kept as an ID so deleting a routine never touches history.
        public var routineID: UUID?
        /// Identifies the original record of an imported workout, so importing twice adds nothing.
        public var importID: String?
        public var healthKitID: UUID?
        public var healthRecorderRaw: String = HealthRecorder.phone.rawValue

        /// The user chose to take it easier. Never add why. A lighter day can be suggested from the menstrual cycle,
        /// which may not be stored anywhere.
        public var isLighter: Bool = false
        /// The time limit chosen, if any.
        public var timeLimitMinutes: Int?
        /// Whether the time limit took sets out. Kept, because `removedData` is not, and a short day must not count as
        /// sets left unfinished.
        public var wasShortened: Bool = false
        /// JSON of what `isLighter` and the time limit took out, to put it back. `nil` once the workout is finished.
        public var removedData: Data?

        @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout)
        public var exercises: [WorkoutExercise]? = []

        public init(title: String = "", startedAt: Date = .now, endedAt: Date? = nil) {
            self.title = title
            self.startedAt = startedAt
            self.endedAt = endedAt
        }
    }

    @Model
    public final class WorkoutExercise {
        public var id: UUID = UUID()
        /// An ID from the built-in catalog or from a `CustomExercise`.
        public var exerciseID: String = ""
        /// The name when it was logged. Shown if the exercise no longer exists.
        public var exerciseName: String = ""
        public var sortIndex: Int = 0
        /// Neighbouring exercises with the same value form a superset.
        public var supersetID: UUID?
        public var notes: String = ""
        /// The answer to "Did that feel steady?" after reaching the top of a rep range. `nil` until it is given.
        public var isSteady: Bool?
        public var workout: Workout?

        @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.exercise)
        public var sets: [WorkoutSet]? = []

        public init(exerciseID: String, exerciseName: String, sortIndex: Int = 0) {
            self.exerciseID = exerciseID
            self.exerciseName = exerciseName
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class WorkoutSet {
        public var id: UUID = UUID()
        public var sortIndex: Int = 0
        public var kindRaw: String = SetKind.working.rawValue
        /// Always kilograms. Convert with `WeightUnit` for display.
        public var weightKilograms: Double?
        public var reps: Int?
        public var durationSeconds: Double?
        public var distanceMeters: Double?
        public var targetRepsLower: Int?
        public var targetRepsUpper: Int?
        /// Rate of perceived exertion, 1 to 10 in half steps.
        public var rpe: Double?
        /// `nil` until the set is ticked off.
        public var completedAt: Date?
        public var exercise: WorkoutExercise?

        public init(
            sortIndex: Int = 0, kind: SetKind = .working,
            weightKilograms: Double? = nil, reps: Int? = nil,
            durationSeconds: Double? = nil, distanceMeters: Double? = nil,
            completedAt: Date? = nil
        ) {
            self.sortIndex = sortIndex
            self.kindRaw = kind.rawValue
            self.weightKilograms = weightKilograms
            self.reps = reps
            self.durationSeconds = durationSeconds
            self.distanceMeters = distanceMeters
            self.completedAt = completedAt
        }
    }
}

extension Workout {
    public var isActive: Bool { endedAt == nil }

    public var orderedExercises: [WorkoutExercise] {
        wasDeleted ? [] : stored(exercises).sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Always add this way. Setting `exercise.workout` stores the same thing, but iOS 18 then does not update screens.
    public func append(_ exercise: WorkoutExercise) {
        exercises = (exercises ?? []) + [exercise]
    }

    public var completedSets: [WorkoutSet] {
        orderedExercises.flatMap(\.orderedSets).filter(\.isCompleted)
    }

    /// Time from start to finish, or `nil` while in progress.
    public var duration: TimeInterval? {
        endedAt.map { max(0, $0.timeIntervalSince(startedAt)) }
    }

    public var healthRecorder: HealthRecorder {
        get { HealthRecorder(rawValue: healthRecorderRaw) ?? .phone }
        set { healthRecorderRaw = newValue.rawValue }
    }
}

extension WorkoutExercise {
    public var orderedSets: [WorkoutSet] {
        wasDeleted ? [] : stored(sets).sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Always add this way, for the same reason as `Workout.append`.
    public func append(_ set: WorkoutSet) {
        sets = (sets ?? []) + [set]
    }
}

extension WorkoutSet {
    public var isCompleted: Bool { completedAt != nil }

    public var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .working }
        set { kindRaw = newValue.rawValue }
    }

    /// Kilograms lifted in this set. Zero when it has no weight or no reps.
    public var volumeKilograms: Double {
        (weightKilograms ?? 0) * Double(reps ?? 0)
    }
}
