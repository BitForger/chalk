import ChalkCore
import Foundation

extension SetField {
    var name: String {
        switch self {
        case .weight: String(localized: "Weight")
        case .reps: String(localized: "Reps")
        case .duration: String(localized: "Time")
        case .distance: String(localized: "Distance")
        }
    }

    func unitName(_ units: DisplayUnits) -> String {
        switch self {
        case .weight: units.weight.symbol
        case .reps: String(localized: "reps")
        case .duration: String(localized: "time")
        case .distance: units.usesMiles ? "mi" : "km"
        }
    }
}

extension WatchSetValues {
    func text(for field: SetField, units: DisplayUnits) -> String? {
        switch field {
        case .weight: weightKilograms.map(units.weight.number)
        case .reps: reps.map { $0.formatted() }
        case .duration:
            durationSeconds.map {
                Duration.seconds($0).formatted(.time(pattern: $0 >= 3600 ? .hourMinuteSecond : .minuteSecond))
            }
        case .distance:
            distanceMeters.map {
                ($0 / units.metersPerDistanceUnit).formatted(.number.precision(.fractionLength(0...2)))
            }
        }
    }

    /// `80 kg × 5` or `5 km · 25:00`.
    func summary(_ tracking: TrackingStyle, _ units: DisplayUnits) -> String? {
        let parts = tracking.fields.compactMap { field -> String? in
            guard let text = text(for: field, units: units) else { return nil }
            return field == .weight || field == .distance ? "\(text) \(field.unitName(units))" : text
        }
        guard !parts.isEmpty else { return nil }
        if parts.count == 1, tracking.fields.contains(.reps), weightKilograms == nil {
            return String(localized: "\(reps ?? 0) reps")
        }
        return parts.joined(separator: tracking == .distanceAndDuration ? " · " : " × ")
    }
}

extension WorkoutSnapshot.Set {
    /// `Set 2 of 3`, counting warm-ups separately.
    func title(at index: Int, of sets: [WorkoutSnapshot.Set]) -> String {
        if kind == .warmUp { return String(localized: "Warm-up") }
        let working = sets.filter { $0.kind != .warmUp }
        let number = sets[...index].count { $0.kind != .warmUp }
        return String(localized: "Set \(number) of \(working.count)")
    }

    /// Last time's numbers, or the target when there is no last time.
    func reference(_ tracking: TrackingStyle, _ units: DisplayUnits) -> String? {
        if let previous = previous?.summary(tracking, units) { return String(localized: "Last: \(previous)") }
        switch (targetRepsLower, targetRepsUpper) {
        case (let lower?, let upper?) where lower != upper: return String(localized: "Target: \(lower)–\(upper) reps")
        case (let reps?, _), (nil, let reps?): return String(localized: "Target: \(reps) reps")
        case (nil, nil): return nil
        }
    }
}
