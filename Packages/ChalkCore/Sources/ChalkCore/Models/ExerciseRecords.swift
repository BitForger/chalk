import Foundation
import SwiftData

extension ChalkSchemaV1 {
    /// An exercise the user made. Built-in exercises live in `ExerciseCatalog`, never in the store,
    /// because each synced device would otherwise add its own copy.
    @Model
    public final class CustomExercise {
        /// `custom.` followed by a UUID, so it can never clash with a catalog ID.
        public var exerciseID: String = "custom.\(UUID().uuidString)"
        public var name: String = ""
        public var instructions: String = ""
        public var primaryMusclesRaw: [String] = []
        public var secondaryMusclesRaw: [String] = []
        public var equipmentRaw: String = Equipment.other.rawValue
        public var trackingRaw: String = TrackingStyle.weightAndReps.rawValue
        public var createdAt: Date = Date.now

        public init(name: String) {
            self.name = name
        }
    }
}

extension ChalkSchemaV5 {
    /// The user's own settings for any exercise. If sync ever produces two for one exercise, the newest wins.
    @Model
    public final class ExercisePreference {
        public var exerciseID: String = ""
        public var isFavorite: Bool = false
        public var isHidden: Bool = false
        /// The user does not want it suggested.
        public var isAvoided: Bool = false
        /// `nil` uses the default rest time from settings.
        public var restSeconds: Double?
        public var note: String = ""
        public var updatedAt: Date = Date.now

        public init(exerciseID: String) {
            self.exerciseID = exerciseID
        }
    }
}
