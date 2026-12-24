import ChalkCore

// Lookups by identity for `$draft[exercise: exercise]`. A binding by position could outlive a removed row and crash.

extension RoutineDraft {
    subscript(exercise fallback: Exercise) -> Exercise {
        get { exercises.first { $0.id == fallback.id } ?? fallback }
        set { update(newValue) }
    }
}

extension RoutineDraft.Exercise {
    subscript(set fallback: RoutineDraft.ExerciseSet) -> RoutineDraft.ExerciseSet {
        get { sets.first { $0.id == fallback.id } ?? fallback }
        set {
            guard let index = sets.firstIndex(where: { $0.id == newValue.id }) else { return }
            sets[index] = newValue
        }
    }
}
