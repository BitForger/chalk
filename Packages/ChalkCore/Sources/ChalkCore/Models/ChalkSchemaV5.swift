import Foundation
import SwiftData

/// The stored data as it is now. Every value is on the item it describes. New in this version are the goal of a routine
/// and the numbers typed for the next workout.
///
/// The rules at the top of `ChalkSchemaV1.swift` apply here too.
public enum ChalkSchemaV5: VersionedSchema {
    public static let versionIdentifier = Schema.Version(5, 0, 0)

    public static var models: [any PersistentModel.Type] {
        [
            Workout.self, WorkoutExercise.self, WorkoutSet.self,
            Routine.self, RoutineExercise.self, RoutineSet.self,
            TrainingPlan.self, ExercisePreference.self, ChalkSchemaV1.CustomExercise.self,
        ]
    }
}
