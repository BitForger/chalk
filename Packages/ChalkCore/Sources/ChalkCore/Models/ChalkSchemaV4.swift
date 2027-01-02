import Foundation
import SwiftData

/// Gives workouts, exercises, plans and preferences the values that versions 2 and 3 kept in records of their own. No
/// store stays at this version: on the way to version 5 the values are moved (see `moveSideRecords`).
public enum ChalkSchemaV4: VersionedSchema {
    public static let versionIdentifier = Schema.Version(4, 0, 0)

    public static var models: [any PersistentModel.Type] {
        [
            ChalkSchemaV5.Workout.self, ChalkSchemaV5.WorkoutExercise.self, ChalkSchemaV5.WorkoutSet.self,
            ChalkSchemaV1.Routine.self, ChalkSchemaV1.RoutineExercise.self, ChalkSchemaV1.RoutineSet.self,
            ChalkSchemaV5.TrainingPlan.self, ChalkSchemaV5.ExercisePreference.self, ChalkSchemaV1.CustomExercise.self,
            ChalkSchemaV2.AvoidedExercise.self, ChalkSchemaV2.SteadinessAnswer.self,
            ChalkSchemaV3.WorkoutAdjustment.self, ChalkSchemaV3.PlanReview.self,
        ]
    }

    /// Puts what versions 2 and 3 kept in records of their own on the items they describe. Of several records for one
    /// item, which sync could produce, the newest counts.
    ///
    /// The store becomes version 5 only after this, so if it is interrupted, it simply runs again. Version 5
    /// drops the old records, so they are not deleted here.
    static func moveSideRecords(in context: ModelContext) throws {
        func newest<Record: PersistentModel, Key: Hashable>(
            _ id: (Record) -> Key, by date: KeyPath<Record, Date> & Sendable
        ) throws -> [Key: Record] {
            Dictionary(
                try context.fetch(FetchDescriptor<Record>(sortBy: [SortDescriptor(date)])).map { (id($0), $0) },
                uniquingKeysWith: { $1 })
        }

        let answers = try newest(\ChalkSchemaV2.SteadinessAnswer.workoutExerciseID, by: \.answeredAt)
        let answered = Array(answers.keys)
        for exercise in try context.fetch(
            FetchDescriptor<WorkoutExercise>(predicate: #Predicate { answered.contains($0.id) })) {
            exercise.isSteady = answers[exercise.id]?.isSteady
        }

        let adjustments = try newest(\ChalkSchemaV3.WorkoutAdjustment.workoutID, by: \.createdAt)
        let adjusted = Array(adjustments.keys)
        for workout in try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { adjusted.contains($0.id) })) {
            guard let adjustment = adjustments[workout.id] else { continue }
            workout.isLighter = adjustment.isLighter
            workout.timeLimitMinutes = adjustment.minutes
            workout.wasShortened = adjustment.wasShortened
            workout.removedData = adjustment.removedData
        }

        let reviews = try newest(\ChalkSchemaV3.PlanReview.planID, by: \.reviewedAt)
        for plan in try context.fetch(FetchDescriptor<TrainingPlan>()) {
            guard let review = reviews[plan.id] else { continue }
            plan.reviewedAt = review.reviewedAt
            plan.rewrittenAt = review.planChangedAt
        }

        let preferences = try newest(\ExercisePreference.exerciseID, by: \.updatedAt)
        for (id, avoided) in try newest(\ChalkSchemaV2.AvoidedExercise.exerciseID, by: \.createdAt) {
            if let preference = preferences[id] {
                preference.isAvoided = true
            } else {
                let preference = ExercisePreference(exerciseID: id)
                preference.isAvoided = true
                preference.updatedAt = avoided.createdAt
                context.insert(preference)
            }
        }
        try context.save()
    }
}
