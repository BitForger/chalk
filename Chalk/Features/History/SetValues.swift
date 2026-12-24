import ChalkCore
import Foundation

/// The numbers of one set, in stored units, detached from the database.
nonisolated struct SetValues: Hashable, Sendable {
    var weightKilograms: Double?
    var reps: Int?
    var durationSeconds: Double?
    var distanceMeters: Double?

    static let empty = SetValues()

    /// The style to show these values in. Normally the exercise's own, unless none of its numbers were
    /// logged, for example because the custom exercise has been deleted and its style is unknown.
    static func style(for sets: [SetValues], preferred: TrackingStyle) -> TrackingStyle {
        let hasWeight = sets.contains { $0.weightKilograms != nil }
        let hasReps = sets.contains { $0.reps != nil }
        let hasDuration = sets.contains { $0.durationSeconds != nil }
        let hasDistance = sets.contains { $0.distanceMeters != nil }
        let isUsable = switch preferred {
        case .weightAndReps, .bodyweightReps: hasWeight || hasReps
        case .duration: hasDuration
        case .distanceAndDuration: hasDistance || hasDuration
        }
        if isUsable { return preferred }
        if hasDistance { return .distanceAndDuration }
        if hasDuration { return .duration }
        if hasWeight { return .weightAndReps }
        return hasReps ? .bodyweightReps : preferred
    }

    /// For example `100 kg × 5`, `+10 kg × 8`, `1:30` or `5 km · 25:00`. Everything logged is shown.
    @MainActor func text(style: TrackingStyle, weightUnit: WeightUnit, distanceUnit: DistanceUnit) -> String {
        var lifted: [String] = []
        if let weightKilograms, style == .weightAndReps || weightKilograms != 0 {
            let sign = style != .weightAndReps && weightKilograms > 0 ? "+" : ""
            lifted.append(sign + weightUnit.string(fromKilograms: weightKilograms))
        }
        if let reps {
            lifted.append(lifted.isEmpty ? String(AttributedString(localized: "^[\(reps) rep](inflect: true)").characters) : reps.formatted())
        }
        var parts = lifted.isEmpty ? [] : [lifted.joined(separator: " × ")]
        if let distanceMeters { parts.append(distanceUnit.string(fromMeters: distanceMeters)) }
        if let durationSeconds { parts.append(durationSeconds.clock) }
        return parts.isEmpty ? String(localized: "No values") : parts.joined(separator: " · ")
    }
}

extension SetValues {
    nonisolated init(_ set: WorkoutSet) {
        self.init(
            weightKilograms: set.weightKilograms, reps: set.reps,
            durationSeconds: set.durationSeconds, distanceMeters: set.distanceMeters)
    }
}
