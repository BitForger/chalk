import Foundation
import SwiftData

extension ChalkSchemaV5 {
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
        /// When the user last decided to carry on with, change or refresh it.
        public var reviewedAt: Date?
        /// When its workouts were last written anew. Earlier workouts were done to other set counts.
        public var rewrittenAt: Date?

        public init(name: String, sortIndex: Int = 0) {
            self.name = name
            self.sortIndex = sortIndex
            sharedID = id
        }
    }
}

extension TrainingPlan {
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
