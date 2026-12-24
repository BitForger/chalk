import Foundation

/// Numbers the user is changing on the watch. It remembers what they saw when they started,
/// so a change made on the phone at the same time is not mistaken for theirs.
public struct SetDraft: Equatable, Sendable {
    private let original: WorkoutSnapshot.Set
    private var edited: SetValues

    public init(_ set: WorkoutSnapshot.Set) {
        original = set
        edited = set.suggested
    }

    public mutating func adjust(_ field: SetField, by clicks: Int, units: DisplayUnits) {
        edited.adjust(field, by: clicks, units: units)
    }

    /// What to show: the edited numbers, and the set's current ones for the rest.
    public func values(over current: WorkoutSnapshot.Set) -> SetValues {
        pick(edited, orIn: current.suggested)
    }

    /// Only the edited numbers.
    public var change: SetChange {
        SetChange(from: original.values, to: pick(edited, orIn: original.values))
    }

    /// The edited numbers together with everything else on screen.
    public func completion(of current: WorkoutSnapshot.Set) -> SetChange {
        SetChange(from: pick(original.values, orIn: current.values), to: values(over: current))
    }

    /// Edited fields from `values`, the others from `rest`.
    private func pick(_ values: SetValues, orIn rest: SetValues) -> SetValues {
        func field<Value: Equatable>(_ path: KeyPath<SetValues, Value?>) -> Value? {
            (edited[keyPath: path] == original.suggested[keyPath: path] ? rest : values)[keyPath: path]
        }
        return SetValues(
            weightKilograms: field(\.weightKilograms), reps: field(\.reps),
            durationSeconds: field(\.durationSeconds), distanceMeters: field(\.distanceMeters))
    }
}
