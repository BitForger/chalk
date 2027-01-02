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
    /// `nil` as long as there is no weight to go on.
    static func next(for sets: [RoutineDraft.ExerciseSet], tracking: TrackingStyle, unit: WeightUnit) -> String? {
        let working = sets.filter { $0.kind == .working || $0.kind == .failure }
        let weights = working.map { set in
            set.startWeightKilograms.map { tracking == .bodyweightReps ? "+\(unit.string(fromKilograms: $0))" : unit.string(fromKilograms: $0) }
        }
        let reps = working.compactMap(\.startReps)
        guard tracking == .weightAndReps || tracking == .bodyweightReps, let weight = weights.first, reps.count == working.count
        else { return nil }
        guard Set(weights).count == 1 else {
            let list = zip(weights, reps).map { weight, reps in weight.map { "\($0) × \(reps.formatted())" } ?? reps.formatted() }
            return String(localized: "Next: \(list.joined(separator: ", "))")
        }
        let counts = (Set(reps).count == 1 ? Array(reps.prefix(1)) : reps).map { $0.formatted() }.joined(separator: ", ")
        if let weight { return String(localized: "Next: \(weight) × \(counts)") }
        guard tracking == .bodyweightReps else { return nil }
        return Set(reps) == [1] ? String(localized: "Next: 1 rep") : String(localized: "Next: \(counts) reps")
    }

    private static func target(of set: RoutineDraft.ExerciseSet, tracking: TrackingStyle) -> String {
        var parts: [String] = []
        if set.kind != .working { parts.append(name(of: set.kind)) }
        switch tracking {
        case .weightAndReps, .bodyweightReps:
            if let range = RoutineDraft.RepRange(lower: set.repsLower, upper: set.repsUpper).ordered {
                parts.append(reps(range))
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

    static func reps(_ range: ClosedRange<Int>) -> String {
        let (lower, upper) = (range.lowerBound, range.upperBound)
        guard lower == upper else { return String(localized: "\(lower)–\(upper) reps") }
        return lower == 1 ? String(localized: "1 rep") : String(localized: "\(lower) reps")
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
