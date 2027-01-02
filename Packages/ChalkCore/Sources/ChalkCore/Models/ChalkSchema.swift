import Foundation
import SwiftData

/// The version every store has once it is open. Everything that needs "the schema" uses this.
///
/// For a new version: move the models it changes to `Earlier` as they are, declare them anew in the new version together
/// with those they have relationships with, and change this, the names below and the migration plan. Devices that sync
/// and still run an older Chalk then ask to be updated (see `SyncVersion` in the app).
///
/// Removing a model cuts off the store's history. iCloud Sync answers that by deleting the synced data from the device
/// and downloading it again, without what was not uploaded yet. Version 5 did it while there were hardly any users.
public typealias CurrentSchema = ChalkSchemaV5

public typealias Workout = ChalkSchemaV5.Workout
public typealias WorkoutExercise = ChalkSchemaV5.WorkoutExercise
public typealias WorkoutSet = ChalkSchemaV5.WorkoutSet
public typealias Routine = ChalkSchemaV5.Routine
public typealias RoutineExercise = ChalkSchemaV5.RoutineExercise
public typealias RoutineSet = ChalkSchemaV5.RoutineSet
public typealias TrainingPlan = ChalkSchemaV5.TrainingPlan
public typealias ExercisePreference = ChalkSchemaV5.ExercisePreference
public typealias CustomExercise = ChalkSchemaV1.CustomExercise

public enum ChalkMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [ChalkSchemaV1.self, ChalkSchemaV2.self, ChalkSchemaV3.self, ChalkSchemaV4.self, ChalkSchemaV5.self]
    }
    public static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: ChalkSchemaV1.self, toVersion: ChalkSchemaV2.self),
            .lightweight(fromVersion: ChalkSchemaV2.self, toVersion: ChalkSchemaV3.self),
            .lightweight(fromVersion: ChalkSchemaV3.self, toVersion: ChalkSchemaV4.self),
            .custom(
                fromVersion: ChalkSchemaV4.self, toVersion: ChalkSchemaV5.self,
                willMigrate: ChalkSchemaV4.moveSideRecords, didMigrate: nil),
        ]
    }
}
