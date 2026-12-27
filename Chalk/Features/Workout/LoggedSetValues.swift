import ChalkCore

/// The numbers of an earlier set. A copy, so it stays valid if that workout is deleted meanwhile.
struct LoggedSetValues: Equatable {
    let isWarmUp: Bool
    private var numbers: [SetEntryValue: Double] = [:]

    init(_ set: WorkoutSet) {
        isWarmUp = set.kind == .warmUp
        for value in [SetEntryValue.weight, .reps, .duration, .distance] {
            numbers[value] = value.stored(in: set)
        }
    }

    init(isWarmUp: Bool, number: (SetEntryValue) -> Double?) {
        self.isWarmUp = isWarmUp
        for value in [SetEntryValue.weight, .reps, .duration, .distance] { numbers[value] = number(value) }
    }

    subscript(value: SetEntryValue) -> Double? { numbers[value] }
}
