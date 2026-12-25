import Foundation
import SwiftData

/// Adds adjustments of a single workout and the reviews of plans. The earlier models are used unchanged,
/// and the new ones refer to them by ID, never by relationship, so nothing already stored has to move.
///
/// The rules at the top of `ChalkSchemaV1.swift` apply here too.
public enum ChalkSchemaV3: VersionedSchema {
    public static let versionIdentifier = Schema.Version(3, 0, 0)

    public static var models: [any PersistentModel.Type] {
        ChalkSchemaV2.models + [WorkoutAdjustment.self, PlanReview.self]
    }
}

public typealias WorkoutAdjustment = ChalkSchemaV3.WorkoutAdjustment
public typealias PlanReview = ChalkSchemaV3.PlanReview
