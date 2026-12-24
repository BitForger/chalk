import ChalkCore
import Foundation

/// One set being edited.
struct SetDraft: Equatable, Identifiable {
    /// The stored set's ID, or a new one if it was added here.
    let id: UUID
    let isNew: Bool
    var kind: SetKind
    var rpe: Double?
    var weight: NumberDraft
    var reps: NumberDraft
    var distance: NumberDraft
    var minutes: NumberDraft
    var seconds: NumberDraft
    private let durationSeconds: Double?

    /// A new, empty set.
    init() {
        self.init(id: UUID(), isNew: true, kind: .working, rpe: nil, values: .empty, weightUnit: .kilograms, distanceUnit: .kilometers)
    }

    init(_ set: WorkoutSet, weightUnit: WeightUnit, distanceUnit: DistanceUnit) {
        self.init(
            id: set.id, isNew: false, kind: set.kind, rpe: set.rpe, values: SetValues(set),
            weightUnit: weightUnit, distanceUnit: distanceUnit)
    }

    private init(
        id: UUID, isNew: Bool, kind: SetKind, rpe: Double?, values: SetValues,
        weightUnit: WeightUnit, distanceUnit: DistanceUnit
    ) {
        self.id = id
        self.isNew = isNew
        self.kind = kind
        self.rpe = rpe
        durationSeconds = values.durationSeconds
        weight = NumberDraft(
            stored: values.weightKilograms, shown: values.weightKilograms.map(weightUnit.value(fromKilograms:)))
        reps = NumberDraft(stored: values.reps.map(Double.init), shown: values.reps.map(Double.init))
        distance = NumberDraft(
            stored: values.distanceMeters, shown: values.distanceMeters.map(distanceUnit.value(fromMeters:)),
            decimals: 3)
        let total = values.durationSeconds.map { $0.rounded() }
        let wholeMinutes = total.map { ($0 / 60).rounded(.down) }
        let restSeconds = total.map { $0.truncatingRemainder(dividingBy: 60) }
        minutes = NumberDraft(stored: wholeMinutes, shown: wholeMinutes)
        seconds = NumberDraft(stored: restSeconds, shown: restSeconds)
    }

    private init(copying other: SetDraft) {
        id = UUID()
        isNew = true
        kind = other.kind == .warmUp ? .warmUp : .working
        rpe = nil
        weight = other.weight
        reps = other.reps
        distance = other.distance
        minutes = other.minutes
        seconds = other.seconds
        durationSeconds = other.durationSeconds
    }

    /// A new set with the same numbers.
    func copy() -> SetDraft { SetDraft(copying: self) }

    /// Whether any number was typed over.
    var isEdited: Bool { [weight, reps, distance, minutes, seconds].contains(where: \.isEdited) }

    /// The numbers in stored units.
    func values(weightUnit: WeightUnit, distanceUnit: DistanceUnit) throws -> SetValues {
        SetValues(
            weightKilograms: try weight.value(toStored: weightUnit.kilograms(from:)),
            reps: try reps.value().map { value in
                guard let whole = Int(exactly: value) else { throw WorkoutDraftError.notWholeReps(reps.text) }
                return whole
            },
            durationSeconds: try duration(),
            distanceMeters: try distance.value(toStored: distanceUnit.meters(from:)))
    }

    private func duration() throws -> Double? {
        guard minutes.isEdited || seconds.isEdited else { return durationSeconds }
        let (minutes, seconds) = (try minutes.value(), try seconds.value())
        let total = (minutes ?? 0) * 60 + (seconds ?? 0)
        return total > 0 ? total : nil
    }
}
