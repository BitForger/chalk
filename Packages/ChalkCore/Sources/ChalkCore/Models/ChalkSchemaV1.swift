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
/// Once a version has shipped, never edit it. Add a new one and a migration stage instead (see `ChalkSchema.swift`).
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
