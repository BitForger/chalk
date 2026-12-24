import Foundation
import SwiftData

extension ChalkSchemaV1 {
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
}

extension ChalkSchemaV1.Routine {
    public var orderedExercises: [RoutineExercise] {
        wasDeleted ? [] : (exercises ?? []).sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Always add this way, for the same reason as `Workout.append`.
    public func append(_ exercise: RoutineExercise) {
        exercises = (exercises ?? []) + [exercise]
    }
}

extension ChalkSchemaV1.RoutineExercise {
    public var orderedSets: [RoutineSet] {
        wasDeleted ? [] : (sets ?? []).sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Always add this way, for the same reason as `Workout.append`.
    public func append(_ set: RoutineSet) {
        sets = (sets ?? []) + [set]
    }
}

extension ChalkSchemaV1.RoutineSet {
    public var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .working }
        set { kindRaw = newValue.rawValue }
    }
}
