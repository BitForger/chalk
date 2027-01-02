import Foundation
import SwiftData

// The models version 5 replaced, exactly as they shipped. Only migration reads them. Never edit them.

extension ChalkSchemaV1 {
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

    /// A reusable workout template.
    @Model
    public final class Routine {
        public var id: UUID = UUID()
        public var name: String = ""
        public var notes: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now

        @Relationship(deleteRule: .cascade, inverse: \RoutineExercise.routine)
        public var exercises: [RoutineExercise]? = []

        public init(name: String, sortIndex: Int = 0) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class RoutineExercise {
        public var id: UUID = UUID()
        public var exerciseID: String = ""
        public var exerciseName: String = ""
        public var sortIndex: Int = 0
        public var supersetID: UUID?
        public var notes: String = ""
        public var routine: Routine?

        @Relationship(deleteRule: .cascade, inverse: \RoutineSet.exercise)
        public var sets: [RoutineSet]? = []

        public init(exerciseID: String, exerciseName: String, sortIndex: Int = 0) {
            self.exerciseID = exerciseID
            self.exerciseName = exerciseName
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class RoutineSet {
        public var id: UUID = UUID()
        public var sortIndex: Int = 0
        public var kindRaw: String = SetKind.working.rawValue
        public var weightKilograms: Double?
        public var targetRepsLower: Int?
        public var targetRepsUpper: Int?
        public var durationSeconds: Double?
        public var distanceMeters: Double?
        public var exercise: RoutineExercise?

        public init(
            sortIndex: Int = 0, kind: SetKind = .working, weightKilograms: Double? = nil,
            targetRepsLower: Int? = nil, targetRepsUpper: Int? = nil
        ) {
            self.sortIndex = sortIndex
            self.kindRaw = kind.rawValue
            self.weightKilograms = weightKilograms
            self.targetRepsLower = targetRepsLower
            self.targetRepsUpper = targetRepsUpper
        }
    }

    /// The user's own settings for any exercise. If sync ever produces two for one exercise, the newest wins.
    @Model
    public final class ExercisePreference {
        public var exerciseID: String = ""
        public var isFavorite: Bool = false
        public var isHidden: Bool = false
        /// `nil` uses the default rest time from settings.
        public var restSeconds: Double?
        public var note: String = ""
        public var updatedAt: Date = Date.now

        public init(exerciseID: String) {
            self.exerciseID = exerciseID
        }
    }
}
