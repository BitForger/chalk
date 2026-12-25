import Foundation
import SwiftData

/// Puts a received plan into Chalk.
///
/// The exercises the sender made are stored first, one save each, and the plan and its routines after them
/// in a single save. Routines therefore never point at an exercise that is missing. If storing the plan fails,
/// no plan or routine is left behind; exercises already stored stay, are harmless on their own, and are found
/// by ID on the next try. History is never touched.
@MainActor
public struct PlanImporter {
    private let store: PlanStore
    private let library: ExerciseLibrary

    public init(context: ModelContext, library: ExerciseLibrary) {
        self.init(store: PlanStore(context: context), library: library)
    }

    /// Tests pass a store whose saves fail.
    init(store: PlanStore, library: ExerciseLibrary) {
        self.store = store
        self.library = library
    }

    /// The plan this file would update.
    public func existingPlan(for file: PlanFile) throws -> TrainingPlan? {
        try store.plan(sharedID: file.sharedID)
    }

    /// The file's days as they would be stored. For showing them; nothing is changed.
    public func days(of file: PlanFile) -> [RoutineDraft] {
        let sent = Dictionary(
            file.customExercises.map { ($0.exerciseID, ExerciseDefinition($0)) }, uniquingKeysWith: { first, _ in first })
        return file.days.enumerated().map { index, day in
            var draft = RoutineDraft()
            let name = day.name.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.name = name.isEmpty ? String(localized: "Day \(index + 1)", bundle: .module) : name
            draft.notes = day.notes
            var supersets: [Int: UUID] = [:]
            for source in day.exercises {
                // What the user already has wins over what the file says about it.
                let definition = library.definition(for: source.exerciseID) ?? sent[source.exerciseID]
                    ?? Self.standIn(for: source)
                draft.add(definition)
                guard var exercise = draft.exercises.last else { continue }
                exercise.notes = source.notes
                exercise.supersetID = source.superset.map { number in
                    let id = supersets[number] ?? UUID()
                    supersets[number] = id
                    return id
                }
                exercise.sets = source.sets.map(RoutineDraft.ExerciseSet.init)
                exercise.usesRepRange = exercise.sets.contains { $0.repsLower != $0.repsUpper }
                draft.update(exercise)
            }
            // Splits or ends supersets that are not neighbours.
            draft.reorder(draft.exercises.map(\.id))
            return draft
        }
    }

    /// Adds the plan as a new one. It keeps the file's identity unless a plan here has it already, so that
    /// a later update is never ambiguous.
    @discardableResult
    public func add(_ file: PlanFile) throws -> TrainingPlan {
        let isKnown = try existingPlan(for: file) != nil
        try addExercises(of: file)
        return try store.create(
            name: name(of: file), request: file.request, sharedID: isKnown ? nil : file.sharedID, days: days(of: file))
    }

    /// Makes `plan` match the file. Its routines keep their IDs, so earlier workouts still belong to it.
    /// Changes made to the plan are lost: ask first. A workout in progress has its own copy and is not affected.
    public func replace(_ plan: TrainingPlan, with file: PlanFile) throws {
        try addExercises(of: file)
        try store.replace(plan, name: name(of: file), request: file.request, days: days(of: file))
    }

    private func addExercises(of file: PlanFile) throws {
        let used = Set(file.days.flatMap(\.exercises).map(\.exerciseID))
        for custom in file.customExercises where used.contains(custom.exerciseID) {
            try library.addCustom(ExerciseDefinition(custom))
        }
    }

    private func name(of file: PlanFile) -> String {
        let name = file.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? String(localized: "Workout Plan", bundle: .module) : name
    }

    /// For an exercise this version of Chalk doesn't have. Its ID is kept, so that an update brings it back.
    private static func standIn(for exercise: PlanFile.Exercise) -> ExerciseDefinition {
        let name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let tracking: TrackingStyle = exercise.sets.contains { $0.distanceMeters != nil } ? .distanceAndDuration
            : exercise.sets.contains { $0.durationSeconds != nil } ? .duration : .weightAndReps
        return ExerciseDefinition(
            id: exercise.exerciseID,
            name: name.isEmpty ? exercise.exerciseID.replacingOccurrences(of: "_", with: " ") : name,
            tracking: tracking, isCustom: true)
    }
}

extension ExerciseDefinition {
    init(_ sent: PlanFile.CustomExercise) {
        self.init(
            id: sent.exerciseID, name: sent.name,
            primaryMuscles: sent.primaryMuscles.compactMap(Muscle.init),
            secondaryMuscles: sent.secondaryMuscles.compactMap(Muscle.init),
            equipment: Equipment(rawValue: sent.equipment) ?? .other,
            tracking: TrackingStyle(rawValue: sent.tracking) ?? .weightAndReps,
            instructions: sent.instructions.isEmpty ? [] : [sent.instructions],
            isCustom: true)
    }
}

extension RoutineDraft.ExerciseSet {
    init(_ sent: PlanFile.PlanSet) {
        self.init()
        kind = SetKind(rawValue: sent.kind) ?? .working
        repsLower = sent.repsLower ?? sent.repsUpper
        repsUpper = sent.repsUpper ?? sent.repsLower
        durationSeconds = sent.durationSeconds
        distanceMeters = sent.distanceMeters
    }
}
