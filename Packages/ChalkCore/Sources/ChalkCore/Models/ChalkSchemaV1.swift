import Foundation
import SwiftData

/// The first version of the stored data.
///
/// Rules every model must follow, so it stays ready for iCloud:
/// - every attribute has a default value or is optional
/// - every relationship is optional and has an inverse
/// - no unique constraints
/// - order is stored in `sortIndex`, because relationships are unordered
///
/// The store itself stays local on purpose, see `ChalkStore.shared()`. `Sync/` copies items, so a new stored field
/// is synced only once it is in the `ChalkBackup` records and `Sync/` writes it back.
///
/// Once a version has shipped, never edit it. Add `ChalkSchemaV2` and a migration stage instead.
public enum ChalkSchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)

    public static var models: [any PersistentModel.Type] {
        [
            Workout.self, WorkoutExercise.self, WorkoutSet.self,
            Routine.self, RoutineExercise.self, RoutineSet.self,
            CustomExercise.self, ExercisePreference.self,
        ]
    }
}

public enum ChalkMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [ChalkSchemaV1.self, ChalkSchemaV2.self, ChalkSchemaV3.self]
    }
    public static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: ChalkSchemaV1.self, toVersion: ChalkSchemaV2.self),
            .lightweight(fromVersion: ChalkSchemaV2.self, toVersion: ChalkSchemaV3.self),
        ]
    }
}

public typealias Workout = ChalkSchemaV1.Workout
public typealias WorkoutExercise = ChalkSchemaV1.WorkoutExercise
public typealias WorkoutSet = ChalkSchemaV1.WorkoutSet
public typealias Routine = ChalkSchemaV1.Routine
public typealias RoutineExercise = ChalkSchemaV1.RoutineExercise
public typealias RoutineSet = ChalkSchemaV1.RoutineSet
public typealias CustomExercise = ChalkSchemaV1.CustomExercise
public typealias ExercisePreference = ChalkSchemaV1.ExercisePreference
