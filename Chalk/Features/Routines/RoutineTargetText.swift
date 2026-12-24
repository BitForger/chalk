import ChalkCore
import Foundation

/// Describes targets in words: `3 sets · 8–12 reps · 80 kg`.
enum RoutineTargetText {
    /// One line for each run of equal sets.
    static func lines(
        for sets: [RoutineDraft.ExerciseSet], tracking: TrackingStyle, unit: WeightUnit
    ) -> [String] {
        var runs: [(target: String, count: Int)] = []
        for set in sets {
            let target = target(of: set, tracking: tracking, unit: unit)
            if runs.last?.target == target { runs[runs.count - 1].count += 1 } else { runs.append((target, 1)) }
        }
        return runs.map { run in
            let count = run.count == 1 ? String(localized: "1 set") : String(localized: "\(run.count) sets")
            return run.target.isEmpty ? count : "\(count) · \(run.target)"
        }
    }

    private static func target(
        of set: RoutineDraft.ExerciseSet, tracking: TrackingStyle, unit: WeightUnit
    ) -> String {
        var parts: [String] = []
        if set.kind != .working { parts.append(name(of: set.kind)) }
        switch tracking {
        case .weightAndReps, .bodyweightReps:
            let reps = set.orderedReps
            if let lower = reps.lower, let upper = reps.upper {
                if lower != upper {
                    parts.append(String(localized: "\(lower)–\(upper) reps"))
                } else {
                    parts.append(lower == 1 ? String(localized: "1 rep") : String(localized: "\(lower) reps"))
                }
            }
            if let weight = set.weightKilograms {
                let text = unit.string(fromKilograms: weight)
                parts.append(tracking == .bodyweightReps ? "+\(text)" : text)
            }
        case .duration:
            if let duration = set.durationSeconds { parts.append(duration.clock) }
        case .distanceAndDuration:
            if let distance = set.distanceMeters {
                parts.append("\(RoutineInput.text(value(ofMeters: distance))) \(RoutineInput.distanceUnit().symbol)")
            }
            if let duration = set.durationSeconds { parts.append(duration.clock) }
        }
        return parts.joined(separator: " · ")
    }

    static func name(of kind: SetKind) -> String {
        switch kind {
        case .working: String(localized: "Working")
        case .warmUp: String(localized: "Warm-up")
        case .drop: String(localized: "Drop")
        case .failure: String(localized: "To failure")
        }
    }

    static func value(ofMeters meters: Double) -> Double {
        Measurement(value: meters, unit: UnitLength.meters).converted(to: RoutineInput.distanceUnit()).value
    }

    static func meters(from value: Double) -> Double {
        Measurement(value: value, unit: RoutineInput.distanceUnit()).converted(to: .meters).value
    }
}
