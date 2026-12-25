import ChalkCore

extension ExerciseLibrary {
    /// What plans must not offer. Hiding an exercise says the same as avoiding it.
    var unsuggestedIDs: Set<String> { avoidedIDs.union(all.lazy.map(\.id).filter(isHidden)) }

    /// Exercises that could take this one's place, best first.
    /// - Parameter excluded: Ones the workouts already have.
    func replacements(for id: String, equipment: Set<Equipment>, excluding excluded: Set<String>) -> [ExerciseDefinition] {
        PlanBuilder()
            .alternatives(for: id, equipment: equipment, avoiding: unsuggestedIDs.union(excluded))
            .prefix(6)
            .compactMap(definition(for:))
    }
}

extension TrainingPlan {
    /// The equipment the plan was built for. Everything, when that is not known.
    var equipment: Set<Equipment> { request?.equipment ?? Set(Equipment.allCases) }

    /// The plan's workouts in order, picked out of routines that a query keeps current.
    func days(in routines: [Routine]) -> [Routine] {
        guard !wasDeleted else { return [] }
        return routineIDs.compactMap { id in routines.first { $0.id == id } }
    }
}
