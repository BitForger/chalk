extension PlanRefresher.Result {
    /// The plan with only these swaps made.
    /// - Parameter original: The days this result was made from.
    public func days(from original: [RoutineDraft], keeping chosen: Set<PlanRefresher.Swap>) -> [RoutineDraft] {
        original.enumerated().map { index, day in
            var day = day
            guard days.indices.contains(index) else { return day }
            // In the plan's order, so the result does not depend on how a set happens to be walked.
            for swap in swaps where swap.day == index && chosen.contains(swap) {
                // A new exercise sits where the old one was.
                guard let position = day.exercises.firstIndex(where: { $0.exerciseID == swap.oldID }),
                      days[index].exercises.indices.contains(position) else { continue }
                day.put(days[index].exercises[position], inPlaceOf: day.exercises[position].id)
            }
            return day
        }
    }
}

private extension RoutineDraft {
    mutating func put(_ source: Exercise, inPlaceOf old: Exercise.ID) {
        add(ExerciseDefinition(id: source.exerciseID, name: source.name))
        guard var new = exercises.last else { return }
        new.supersetID = source.supersetID
        new.notes = source.notes
        new.sets = source.sets
        new.usesRepRange = source.usesRepRange
        update(new)
        // Next to the old one before that goes, so a superset is never seen as broken up.
        var order = exercises.map(\.id).filter { $0 != new.id }
        guard let index = order.firstIndex(of: old) else { return }
        order.insert(new.id, at: index + 1)
        reorder(order)
        remove(old)
    }
}
