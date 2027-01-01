import Foundation
import SwiftData

extension SyncDocument {
    /// Every item that is synced, sorted by key. Reads with its own context, away from the main thread, so it
    /// sees everything that has been saved, and nothing that has not.
    @concurrent
    public static func all(in container: ModelContainer) async throws -> [SyncDocument] {
        try all(from: ModelContext(container))
    }

    static func all(from context: ModelContext) throws -> [SyncDocument] {
        // Held until the end so that the relationships below are already in memory.
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        let routineSets = try context.fetch(FetchDescriptor<RoutineSet>())
        try Task.checkCancellation()
        var entries = FetchDescriptor<WorkoutExercise>()
        entries.relationshipKeyPathsForPrefetching = [\.sets]
        var planned = FetchDescriptor<RoutineExercise>()
        planned.relationshipKeyPathsForPrefetching = [\.sets]
        let loaded = try (context.fetch(entries), context.fetch(planned))
        try Task.checkCancellation()

        let answers = Dictionary(
            grouping: try context.fetch(FetchDescriptor<SteadinessAnswer>()), by: \.workoutExerciseID)
        let adjustments = Dictionary(grouping: try context.fetch(FetchDescriptor<WorkoutAdjustment>()), by: \.workoutID)
        let reviews = Dictionary(grouping: try context.fetch(FetchDescriptor<PlanReview>()), by: \.planID)

        var found: [SyncDocument] = []
        func read<Model: PersistentModel>(
            _ type: Model.Type, where predicate: Predicate<Model>? = nil, as document: (Model) throws -> SyncDocument
        ) throws {
            for model in try context.fetch(FetchDescriptor<Model>(predicate: predicate)) {
                try Task.checkCancellation()
                found.append(try document(model))
            }
        }
        try withExtendedLifetime((sets, routineSets, loaded)) {
            try read(Workout.self, where: #Predicate { $0.endedAt != nil }) { workout in
                try SyncDocument(
                    workout, answers: workout.orderedExercises.flatMap { answers[$0.id] ?? [] },
                    adjustments: adjustments[workout.id] ?? [])
            }
            try read(Routine.self) { try SyncDocument(.routine(.init($0))) }
            try read(TrainingPlan.self) { try SyncDocument($0, reviews: reviews[$0.id] ?? []) }
            try read(CustomExercise.self) { try SyncDocument(.customExercise(.init($0))) }
            try read(ExercisePreference.self) { try SyncDocument(.preference(.init($0))) }
            try read(AvoidedExercise.self) { try SyncDocument(.avoidedExercise(.init($0))) }
        }
        return onePerKey(found)
    }

    /// The same bytes as `all` gives for this key, from what `context` holds, saved or not.
    static func current(_ key: SyncKey, in context: ModelContext) throws -> SyncDocument? {
        let found: [SyncDocument] = switch key.kind {
        case .workout:
            try context.stored(Workout.self, for: key).filter { !$0.isActive }.map { workout in
                try SyncDocument(
                    workout, answers: context.steadinessAnswers(for: workout.orderedExercises.map(\.id)),
                    adjustments: context.adjustments(for: [workout.id]))
            }
        case .routine:
            try context.stored(Routine.self, for: key).map { try SyncDocument(.routine(.init($0))) }
        case .plan:
            try context.stored(TrainingPlan.self, for: key).map {
                try SyncDocument($0, reviews: context.reviews(of: $0.id))
            }
        case .customExercise:
            try context.stored(CustomExercise.self, for: key).map { try SyncDocument(.customExercise(.init($0))) }
        case .preference:
            try context.stored(ExercisePreference.self, for: key).map { try SyncDocument(.preference(.init($0))) }
        case .avoidedExercise:
            try context.stored(AvoidedExercise.self, for: key).map { try SyncDocument(.avoidedExercise(.init($0))) }
        }
        return onePerKey(found).first
    }

    /// If two stored items have one key, the same one must win every time: the newest preference, as its model
    /// says, and otherwise whichever has the greater digest.
    private static func onePerKey(_ documents: [SyncDocument]) -> [SyncDocument] {
        let syncable = documents.filter { $0.key.recordName.utf8.count <= SyncKey.longestRecordName }
        return Dictionary(syncable.map { ($0.key, $0) }, uniquingKeysWith: { first, second in
            (first.editedAt ?? .distantPast, first.digest) > (second.editedAt ?? .distantPast, second.digest)
                ? first : second
        })
        .values.sorted { $0.key < $1.key }
    }

    private init(_ workout: Workout, answers: [SteadinessAnswer], adjustments: [WorkoutAdjustment]) throws {
        let newest = adjustments.map(ChalkBackup.AdjustmentRecord.init).max {
            ($0.createdAt, $0.minutes ?? 0, $0.isLighter ? 1 : 0, $0.wasShortened ? 1 : 0)
                < ($1.createdAt, $1.minutes ?? 0, $1.isLighter ? 1 : 0, $1.wasShortened ? 1 : 0)
        }
        try self.init(.workout(.init(
            workout: .init(workout), steadiness: answers.map(ChalkBackup.SteadinessRecord.init), adjustment: newest)))
    }

    private init(_ plan: TrainingPlan, reviews: [PlanReview]) throws {
        let newest = reviews.map(ChalkBackup.ReviewRecord.init).max {
            ($0.reviewedAt, $0.planChangedAt ?? .distantPast) < ($1.reviewedAt, $1.planChangedAt ?? .distantPast)
        }
        try self.init(.plan(.init(plan: .init(plan), review: newest)))
    }
}

extension ModelContext {
    /// Every stored item with this key. There should be at most one.
    func stored<Model: SyncedModel>(_ type: Model.Type, for key: SyncKey) throws -> [Model] {
        try fetch(Model.descriptor(id: key.id))
    }
}

/// A model that is an item of its own. What belongs to it refers to it.
protocol SyncedModel: PersistentModel {
    static func descriptor(id: String) -> FetchDescriptor<Self>
}

/// An ID that is not a UUID finds nothing.
private func uuid(_ id: String) -> UUID {
    UUID(uuidString: id) ?? UUID()
}

extension ChalkSchemaV1.Workout: SyncedModel {
    static func descriptor(id: String) -> FetchDescriptor<Workout> {
        let id = uuid(id)
        return FetchDescriptor(predicate: #Predicate { $0.id == id })
    }
}

extension ChalkSchemaV1.Routine: SyncedModel {
    static func descriptor(id: String) -> FetchDescriptor<Routine> {
        let id = uuid(id)
        return FetchDescriptor(predicate: #Predicate { $0.id == id })
    }
}

extension ChalkSchemaV2.TrainingPlan: SyncedModel {
    static func descriptor(id: String) -> FetchDescriptor<TrainingPlan> {
        let id = uuid(id)
        return FetchDescriptor(predicate: #Predicate { $0.id == id })
    }
}

extension ChalkSchemaV1.CustomExercise: SyncedModel {
    static func descriptor(id: String) -> FetchDescriptor<CustomExercise> {
        FetchDescriptor(predicate: #Predicate { $0.exerciseID == id })
    }
}

extension ChalkSchemaV1.ExercisePreference: SyncedModel {
    /// Newest first, which is the one that counts.
    static func descriptor(id: String) -> FetchDescriptor<ExercisePreference> {
        FetchDescriptor(
            predicate: #Predicate { $0.exerciseID == id }, sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
    }
}

extension ChalkSchemaV2.AvoidedExercise: SyncedModel {
    static func descriptor(id: String) -> FetchDescriptor<AvoidedExercise> {
        FetchDescriptor(predicate: #Predicate { $0.exerciseID == id })
    }
}
