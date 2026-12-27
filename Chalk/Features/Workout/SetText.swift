import ChalkCore
import Foundation

/// Words for sets on the workout's screens.
enum SetText {
    /// `Set 2 of 3`, or `Warm-up set 1 of 2`. Warm-ups are counted on their own, so the first working set is always 1.
    static func position(of set: WorkoutSet, in exercise: WorkoutExercise) -> String {
        let (number, count) = place(of: set, in: exercise)
        return set.kind == .warmUp
            ? String(localized: "Warm-up set \(number) of \(count)") : String(localized: "Set \(number) of \(count)")
    }

    /// `Set 2`, or `Warm-up 1`.
    static func name(of set: WorkoutSet, in exercise: WorkoutExercise) -> String {
        let number = place(of: set, in: exercise).number
        return set.kind == .warmUp ? String(localized: "Warm-up \(number)") : String(localized: "Set \(number)")
    }

    /// `2`, or `W1`, where there is no room for more.
    static func shortName(of set: WorkoutSet, in exercise: WorkoutExercise) -> String {
        let number = place(of: set, in: exercise).number
        return set.kind == .warmUp
            ? String(localized: "W\(number)", comment: "A warm-up set, as short as possible") : number.formatted()
    }

    private static func place(of set: WorkoutSet, in exercise: WorkoutExercise) -> (number: Int, count: Int) {
        let alike = exercise.orderedSets.filter { ($0.kind == .warmUp) == (set.kind == .warmUp) }
        return ((alike.firstIndex { $0 === set } ?? 0) + 1, alike.count)
    }
}

extension SetEntryFormat {
    /// `155 lb × 5`, `8 reps`, `1:30`. Like `summary`, with units, for places without columns.
    func text(_ set: LoggedSetValues, style: TrackingStyle) -> String? {
        switch style {
        case .weightAndReps, .bodyweightReps:
            let reps = set[.reps].map { Int($0) }
            guard let weight = set[.weight], weight > 0 else {
                return reps.map { String(AttributedString(localized: "^[\($0) rep](inflect: true)").characters) }
            }
            let sign = style == .bodyweightReps ? "+" : ""
            return "\(sign)\(text(weight, for: .weight)) \(weightUnit.symbol) × \(reps?.formatted() ?? "–")"
        case .duration, .distanceAndDuration:
            return summary(of: set, style: style)
        }
    }
}
