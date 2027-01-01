import Foundation
import SwiftData

extension WorkoutSessionStore {
    /// Makes the store hold what iCloud holds, in one save. The workout in progress is never touched, and neither
    /// is an item that changed since the plan was made. Reload `ExerciseLibrary` afterwards.
    ///
    /// Observers hear of deleted workouts only: told of a new or edited one, Health would export it again.
    /// - Returns: For each change that is now in place, the digest of the item as it is here, `nil` if it is
    ///   gone. Pass it to `SyncLedger.didApply`.
    public func applySynced(_ changes: [SyncChange]) throws -> [SyncKey: String?] {
        var applied: [SyncKey] = []
        var deleted: [(id: UUID, healthKitID: UUID?)] = []
        try commit {
            for change in changes {
                if change.key.kind == .workout,
                   try context.stored(Workout.self, for: change.key).contains(where: \.isActive) { continue }
                let current = try SyncDocument.current(change.key, in: context)
                // It may be in place already, for example after a save that failed.
                if current?.digest != change.document?.storedDigest {
                    guard current?.digest == change.expected else { continue }
                    let before = Self.planParts(of: current)
                    if let document = change.document {
                        try write(document)
                    } else if change.key.kind == .workout {
                        for workout in try context.stored(Workout.self, for: change.key) {
                            deleted.append((workout.id, workout.healthKitID))
                            try deleteWithRelated(workout)
                        }
                    } else {
                        try delete(change.key)
                    }
                    if before != Self.planParts(of: change.document) { planChanges += 1 }
                }
                applied.append(change.key)
            }
        } then: {
            for workout in deleted {
                notify { $0.finishedWorkoutDidDelete(id: workout.id, healthKitID: workout.healthKitID) }
            }
        }
        var digests: [SyncKey: String?] = [:]
        for key in applied { digests.updateValue(try SyncDocument.current(key, in: context)?.digest, forKey: key) }
        return digests
    }

    /// What of a workout `planChanges` is about.
    private static func planParts(
        of document: SyncDocument?
    ) -> ([ChalkBackup.SteadinessRecord], ChalkBackup.AdjustmentRecord?) {
        guard case .workout(let contents)? = try? document?.contents() else { return ([], nil) }
        return (contents.steadiness, contents.adjustment)
    }

    private func delete(_ key: SyncKey) throws {
        func all<Model: SyncedModel>(_ type: Model.Type) throws {
            try context.stored(type, for: key).forEach(context.delete)
        }
        switch key.kind {
        case .workout: break // Has observers to tell.
        case .routine: try all(Routine.self)
        case .plan:
            if let id = UUID(uuidString: key.id) { try context.reviews(of: id).forEach(context.delete) }
            try all(TrainingPlan.self)
        case .customExercise: try all(CustomExercise.self)
        case .preference: try all(ExercisePreference.self)
        case .avoidedExercise: try all(AvoidedExercise.self)
        }
    }

    // MARK: Writing

    private func write(_ document: SyncDocument) throws {
        let key = document.key
        switch try document.contents() {
        case .workout(let contents):
            try write(contents)
        case .routine(let record):
            let routine = try model(for: key) {
                let routine = Routine(name: record.name)
                routine.id = record.id
                return routine
            }
            write(record, to: routine)
        case .plan(let contents):
            try write(contents)
        case .customExercise(let record):
            let exercise = try model(for: key) {
                let exercise = CustomExercise(name: record.name)
                exercise.exerciseID = record.exerciseID
                return exercise
            }
            exercise.update(\.name, to: record.name)
            exercise.update(\.instructions, to: record.instructions)
            exercise.update(\.primaryMusclesRaw, to: record.primaryMusclesRaw)
            exercise.update(\.secondaryMusclesRaw, to: record.secondaryMusclesRaw)
            exercise.update(\.equipmentRaw, to: record.equipmentRaw)
            exercise.update(\.trackingRaw, to: record.trackingRaw)
            exercise.update(\.createdAt, to: record.createdAt)
        case .preference(let record):
            let preference = try model(for: key) { ExercisePreference(exerciseID: record.exerciseID) }
            preference.update(\.isFavorite, to: record.isFavorite)
            preference.update(\.isHidden, to: record.isHidden)
            preference.update(\.restSeconds, to: record.restSeconds)
            preference.update(\.note, to: record.note)
            preference.update(\.updatedAt, to: record.updatedAt)
        case .avoidedExercise(let record):
            let avoided = try model(for: key) { AvoidedExercise(exerciseID: record.exerciseID) }
            avoided.update(\.createdAt, to: record.createdAt)
        }
    }

    /// The stored item to write to, made if there is none. Others with its key go, as only one can count.
    private func model<Model: SyncedModel>(for key: SyncKey, new: () -> Model) throws -> Model {
        let stored = try context.stored(Model.self, for: key)
        stored.dropFirst().forEach(context.delete)
        if let first = stored.first { return first }
        let model = new()
        context.insert(model)
        return model
    }

    private func write(_ contents: SyncContents.Workout) throws {
        let record = contents.workout
        let workout = try model(for: .workout(record.id)) {
            let workout = Workout()
            workout.id = record.id
            return workout
        }
        // Also of the exercises that are about to go.
        let answers = try context.steadinessAnswers(
            for: workout.orderedExercises.map(\.id) + record.exercises.map(\.id))
        let adjustments = try context.adjustments(for: [record.id])

        workout.update(\.title, to: record.title)
        workout.update(\.notes, to: record.notes)
        workout.update(\.startedAt, to: record.startedAt)
        workout.update(\.endedAt, to: record.endedAt)
        workout.update(\.routineID, to: record.routineID)
        workout.update(\.importID, to: record.importID)
        workout.update(\.healthKitID, to: record.healthKitID)
        workout.update(\.healthRecorderRaw, to: record.healthRecorderRaw)
        let gone = match(record.exercises, \.id, with: workout.orderedExercises, \.id) { source in
            let exercise = WorkoutExercise(exerciseID: source.exerciseID, exerciseName: source.exerciseName)
            exercise.id = source.id
            workout.append(exercise)
            return exercise
        } write: { source, exercise in
            exercise.update(\.exerciseID, to: source.exerciseID)
            exercise.update(\.exerciseName, to: source.exerciseName)
            exercise.update(\.sortIndex, to: source.sortIndex)
            exercise.update(\.supersetID, to: source.supersetID)
            exercise.update(\.notes, to: source.notes)
            write(source.sets, to: exercise)
        }
        workout.exercises?.removeAll { exercise in gone.contains { $0 === exercise } }
        gone.forEach(context.delete)

        var unused = Dictionary(grouping: answers, by: \.workoutExerciseID)
        for source in contents.steadiness {
            var stored = unused.removeValue(forKey: source.workoutExerciseID) ?? []
            if let answer = stored.popLast() {
                answer.update(\.isSteady, to: source.isSteady)
                answer.update(\.answeredAt, to: source.answeredAt)
                stored.forEach(context.delete)
            } else {
                source.insert(into: context)
            }
        }
        unused.values.joined().forEach(context.delete)

        var spare = adjustments
        if let source = contents.adjustment {
            if let adjustment = spare.popLast() {
                adjustment.update(\.isLighter, to: source.isLighter)
                adjustment.update(\.minutes, to: source.minutes)
                adjustment.update(\.wasShortened, to: source.wasShortened)
                adjustment.update(\.removedData, to: source.removedData)
                adjustment.update(\.createdAt, to: source.createdAt)
            } else {
                source.insert(into: context)
            }
        }
        spare.forEach(context.delete)
    }

    private func write(_ sets: [ChalkBackup.WorkoutSetRecord], to exercise: WorkoutExercise) {
        let gone = match(sets, \.id, with: exercise.orderedSets, \.id) { source in
            let set = WorkoutSet()
            set.id = source.id
            exercise.append(set)
            return set
        } write: { source, set in
            set.update(\.sortIndex, to: source.sortIndex)
            set.update(\.kindRaw, to: source.kindRaw)
            set.update(\.weightKilograms, to: source.weightKilograms)
            set.update(\.reps, to: source.reps)
            set.update(\.durationSeconds, to: source.durationSeconds)
            set.update(\.distanceMeters, to: source.distanceMeters)
            set.update(\.targetRepsLower, to: source.targetRepsLower)
            set.update(\.targetRepsUpper, to: source.targetRepsUpper)
            set.update(\.rpe, to: source.rpe)
            set.update(\.completedAt, to: source.completedAt)
        }
        exercise.sets?.removeAll { set in gone.contains { $0 === set } }
        gone.forEach(context.delete)
    }

    private func write(_ record: ChalkBackup.RoutineRecord, to routine: Routine) {
        routine.update(\.name, to: record.name)
        routine.update(\.notes, to: record.notes)
        routine.update(\.sortIndex, to: record.sortIndex)
        routine.update(\.createdAt, to: record.createdAt)
        let gone = match(record.exercises, \.id, with: routine.orderedExercises, \.id) { source in
            let exercise = RoutineExercise(exerciseID: source.exerciseID, exerciseName: source.exerciseName)
            exercise.id = source.id
            routine.append(exercise)
            return exercise
        } write: { source, exercise in
            exercise.update(\.exerciseID, to: source.exerciseID)
            exercise.update(\.exerciseName, to: source.exerciseName)
            exercise.update(\.sortIndex, to: source.sortIndex)
            exercise.update(\.supersetID, to: source.supersetID)
            exercise.update(\.notes, to: source.notes)
            write(source.sets, to: exercise)
        }
        routine.exercises?.removeAll { exercise in gone.contains { $0 === exercise } }
        gone.forEach(context.delete)
    }

    private func write(_ sets: [ChalkBackup.RoutineSetRecord], to exercise: RoutineExercise) {
        let gone = match(sets, \.id, with: exercise.orderedSets, \.id) { source in
            let set = RoutineSet()
            set.id = source.id
            exercise.append(set)
            return set
        } write: { source, set in
            set.update(\.sortIndex, to: source.sortIndex)
            set.update(\.kindRaw, to: source.kindRaw)
            set.update(\.weightKilograms, to: source.weightKilograms)
            set.update(\.targetRepsLower, to: source.targetRepsLower)
            set.update(\.targetRepsUpper, to: source.targetRepsUpper)
            set.update(\.durationSeconds, to: source.durationSeconds)
            set.update(\.distanceMeters, to: source.distanceMeters)
        }
        exercise.sets?.removeAll { set in gone.contains { $0 === set } }
        gone.forEach(context.delete)
    }

    private func write(_ contents: SyncContents.Plan) throws {
        let record = contents.plan
        let plan = try model(for: .plan(record.id)) {
            let plan = TrainingPlan(name: record.name)
            plan.id = record.id
            return plan
        }
        plan.update(\.name, to: record.name)
        plan.update(\.sortIndex, to: record.sortIndex)
        plan.update(\.createdAt, to: record.createdAt)
        plan.update(\.routineIDStrings, to: record.routineIDStrings)
        plan.update(\.requestData, to: record.requestData)
        plan.update(\.sharedID, to: record.sharedID)

        var spare = try context.reviews(of: record.id)
        if let source = contents.review {
            if let review = spare.popLast() {
                review.update(\.reviewedAt, to: source.reviewedAt)
                review.update(\.planChangedAt, to: source.planChangedAt)
            } else {
                source.insert(into: context)
            }
        }
        spare.forEach(context.delete)
    }

    /// Matches children by ID: writes to those that are there, adds the missing ones and returns the rest.
    private func match<Record, Model: PersistentModel>(
        _ records: [Record], _ recordID: KeyPath<Record, UUID>, with stored: [Model], _ modelID: KeyPath<Model, UUID>,
        add: (Record) -> Model, write: (Record, Model) -> Void
    ) -> [Model] {
        var unused = stored
        for record in records {
            let model = if let index = unused.firstIndex(where: { $0[keyPath: modelID] == record[keyPath: recordID] }) {
                unused.remove(at: index)
            } else {
                add(record)
            }
            write(record, model)
        }
        return unused
    }
}

private extension PersistentModel {
    /// Leaves the property alone when nothing changed, so the model is not marked as modified.
    func update<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Self, Value>, to value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }
}
