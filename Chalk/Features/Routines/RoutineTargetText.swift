import ChalkCore
import Foundation

/// Describes targets in words: `3 sets · 8–12 reps`.
enum RoutineTargetText {
    /// One line for each run of equal sets.
    static func lines(for sets: [RoutineDraft.ExerciseSet], tracking: TrackingStyle) -> [String] {
        var runs: [(target: String, count: Int)] = []
        for set in sets {
            let target = target(of: set, tracking: tracking)
            if runs.last?.target == target { runs[runs.count - 1].count += 1 } else { runs.append((target, 1)) }
        }
        return runs.map { run in
            let count = run.count == 1 ? String(localized: "1 set") : String(localized: "\(run.count) sets")
            return run.target.isEmpty ? count : "\(count) · \(run.target)"
        }
    }

    /// What the next workout starts with: `Next: 140 lb × 8`, or `Next: 135 lb × 12, 11, 9` when the sets differ.
    static func next(weightKilograms: Double?, reps: [Int], tracking: TrackingStyle, unit: WeightUnit) -> String {
        let isEven = Set(reps).count <= 1
        let counts = (isEven ? Array(reps.prefix(1)) : reps).map { $0.formatted() }.joined(separator: ", ")
        guard let weightKilograms else {
            return reps == Array(repeating: 1, count: reps.count)
                ? String(localized: "Next: 1 rep") : String(localized: "Next: \(counts) reps")
        }
        let weight = unit.string(fromKilograms: weightKilograms)
        return String(localized: "Next: \(tracking == .bodyweightReps ? "+\(weight)" : weight) × \(counts)")
    }

    private static func target(of set: RoutineDraft.ExerciseSet, tracking: TrackingStyle) -> String {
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
