import Foundation
import SwiftData

/// The first version of the stored data.
///
/// Rules every model must follow, because the store can sync through iCloud (`ChalkStore.shared(syncs:)`).
/// A store that breaks one cannot be opened with sync:
/// - every attribute has a default value or is optional
/// - every relationship is optional and has an inverse
/// - no unique constraints
/// - order is stored in `sortIndex`, because relationships are unordered
///
/// Once a version has shipped, never edit it. Add `ChalkSchemaV2` and a migration stage instead.
/// A new version also has to be deployed to the CloudKit production schema before a release, or it does not sync.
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
        [ChalkSchemaV1.self, ChalkSchemaV2.self, ChalkSchemaV3.self, ChalkSchemaV4.self]
    }
    public static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: ChalkSchemaV1.self, toVersion: ChalkSchemaV2.self),
            .lightweight(fromVersion: ChalkSchemaV2.self, toVersion: ChalkSchemaV3.self),
            .lightweight(fromVersion: ChalkSchemaV3.self, toVersion: ChalkSchemaV4.self),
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
