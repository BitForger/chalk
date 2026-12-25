import Foundation
import SwiftData

extension ChalkSchemaV2 {
    /// Routines that are done in turn.
    @Model
    public final class TrainingPlan {
        public var id: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        /// The routines in order. Strings, because iOS 18 stores arrays of them reliably. Use `routineIDs`.
        public var routineIDStrings: [String] = []
        /// JSON of the `PlanRequest` the plan was built from. Use `request`.
        public var requestData: Data?
        /// Travels with a sent plan, so receiving it again can be noticed. A plan made here uses its own ID.
        public var sharedID: UUID = UUID()

        public init(name: String, sortIndex: Int = 0) {
            self.name = name
            self.sortIndex = sortIndex
            sharedID = id
        }
    }

    /// An exercise the user does not want suggested. Sync can produce two for one exercise, which means the same.
    @Model
    public final class AvoidedExercise {
        public var exerciseID: String = ""
        public var createdAt: Date = Date.now

        public init(exerciseID: String) {
            self.exerciseID = exerciseID
        }
    }

    /// The answer to "Did that feel steady?" after reaching the top of a rep range.
    /// If there are two for one exercise of a workout, the newest wins.
    @Model
    public final class SteadinessAnswer {
        public var workoutExerciseID: UUID = UUID()
        public var isSteady: Bool = false
        public var answeredAt: Date = Date.now

        public init(workoutExerciseID: UUID, isSteady: Bool, answeredAt: Date = .now) {
            self.workoutExerciseID = workoutExerciseID
            self.isSteady = isSteady
            self.answeredAt = answeredAt
        }
    }
}

extension ChalkSchemaV2.TrainingPlan {
    public var routineIDs: [UUID] {
        get { routineIDStrings.compactMap { UUID(uuidString: $0) } }
        set { routineIDStrings = newValue.map(\.uuidString) }
    }

    /// `nil` when there is none, or when it was written in a way this version can't read.
    public var request: PlanRequest? {
        get { requestData.flatMap { try? JSONDecoder().decode(PlanRequest.self, from: $0) } }
        set { requestData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }
}
