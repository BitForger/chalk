import Foundation
import SwiftData

extension PlanFile {
    /// What gets sent for a plan. Only reads targets and names, so weights and history cannot slip in.
    @MainActor
    public init(plan: TrainingPlan, context: ModelContext, catalog: ExerciseCatalog = .bundled) throws {
        let routines = try PlanStore(context: context).routines(of: plan)
        let made = Dictionary(
            try context.fetch(FetchDescriptor<ChalkCore.CustomExercise>()).map { ($0.exerciseID, $0) },
            uniquingKeysWith: { first, _ in first })
        var used: [String] = []

        let days = routines.map { routine in
            let draft = RoutineDraft(routine)
            return Day(
                name: Self.clipped(draft.name, to: Limit.name), notes: Self.clipped(draft.notes, to: Limit.notes),
                exercises: draft.exercises.map { exercise in
                    let id = exercise.exerciseID
                    if made[id] != nil, !used.contains(id) { used.append(id) }
                    return Exercise(
                        exerciseID: id,
                        name: Self.clipped(catalog[id]?.name ?? made[id]?.name ?? exercise.name, to: Limit.name),
                        superset: draft.supersetNumber(of: exercise),
                        notes: Self.clipped(exercise.notes, to: Limit.notes),
                        sets: exercise.sets.map(PlanSet.init))
                })
        }
        let custom = used.compactMap { made[$0] }.map { model in
            CustomExercise(
                exerciseID: model.exerciseID, name: Self.clipped(model.name, to: Limit.name),
                instructions: Self.clipped(model.instructions, to: Limit.notes),
                primaryMuscles: model.primaryMusclesRaw, secondaryMuscles: model.secondaryMusclesRaw,
                equipment: model.equipmentRaw, tracking: model.trackingRaw)
        }
        self.init(
            sharedID: plan.sharedID, name: Self.clipped(plan.name, to: Limit.name), request: plan.request,
            days: days, customExercises: custom)
    }
}

extension PlanFile.PlanSet {
    /// Numbers that make no sense are left out, so that one can't stop the plan being sent.
    init(_ set: RoutineDraft.ExerciseSet) {
        func count(_ value: Int?) -> Int? { value.map { min(max($0, 0), PlanFile.Limit.reps) } }
        func amount(_ value: Double?, _ maximum: Double) -> Double? {
            value.flatMap { $0.isFinite && $0 >= 0 ? min($0, maximum) : nil }
        }
        let reps = set.orderedReps
        self.init(
            kind: set.kind.rawValue, repsLower: count(reps.lower), repsUpper: count(reps.upper),
            durationSeconds: amount(set.durationSeconds, PlanFile.Limit.durationSeconds),
            distanceMeters: amount(set.distanceMeters, PlanFile.Limit.distanceMeters))
    }
}
