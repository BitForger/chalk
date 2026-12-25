import Foundation
import SwiftData

/// Adds workout plans. The models of version 1 are used unchanged, and the new ones refer to them
/// by ID, never by relationship, so nothing already stored has to move.
///
/// The rules at the top of `ChalkSchemaV1.swift` apply here too.
public enum ChalkSchemaV2: VersionedSchema {
    public static let versionIdentifier = Schema.Version(2, 0, 0)

    public static var models: [any PersistentModel.Type] {
        ChalkSchemaV1.models + [TrainingPlan.self, AvoidedExercise.self, SteadinessAnswer.self]
    }
}

public typealias TrainingPlan = ChalkSchemaV2.TrainingPlan
public typealias AvoidedExercise = ChalkSchemaV2.AvoidedExercise
public typealias SteadinessAnswer = ChalkSchemaV2.SteadinessAnswer
