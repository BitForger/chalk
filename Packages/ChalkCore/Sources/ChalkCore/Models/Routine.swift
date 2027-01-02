import Foundation
import SwiftData

extension ChalkSchemaV5 {
    /// A reusable workout template.
    @Model
    public final class Routine {
        public var id: UUID = UUID()
        public var name: String = ""
        public var notes: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        /// A `PlanGoal`, once the user has chosen one. Until then a routine of a plan follows the plan. Use `goal`.
        public var goalRaw: String?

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
        /// The reps and weight the user gave the set to start the next workout with, and when. Use `start`.
        public var startReps: Int?
        public var startWeightKilograms: Double?
        public var startChosenAt: Date?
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
}

extension Routine {
    /// `nil` when none was chosen, or when it was written by a version that knows more goals.
    public var goal: PlanGoal? {
        get { goalRaw.flatMap(PlanGoal.init) }
        set { goalRaw = newValue?.rawValue }
    }

    public var orderedExercises: [RoutineExercise] {
        wasDeleted ? [] : stored(exercises).sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Always add this way, for the same reason as `Workout.append`.
    public func append(_ exercise: RoutineExercise) {
        exercises = (exercises ?? []) + [exercise]
    }
}

extension RoutineExercise {
    public var orderedSets: [RoutineSet] {
        wasDeleted ? [] : stored(sets).sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Always add this way, for the same reason as `Workout.append`.
    public func append(_ set: RoutineSet) {
        sets = (sets ?? []) + [set]
    }
}

extension RoutineSet {
    public var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .working }
        set { kindRaw = newValue.rawValue }
    }
    /// `nil` when the user gave it no numbers.
    public var start: SetStart? {
        get {
            startChosenAt.map { SetStart(reps: startReps, weightKilograms: startWeightKilograms, chosenAt: $0) }
        }
        set {
            (startReps, startWeightKilograms, startChosenAt) =
                (newValue?.reps, newValue?.weightKilograms, newValue?.chosenAt)
        }
    }
}
