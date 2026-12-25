import Foundation

/// Turns a few answers into a week of workouts. Plain rules, so the same answers always give the same plan.
///
/// The work is counted in hard sets per muscle per week, never in weight lifted.
public struct PlanBuilder: Sendable {
    private let exercises: [PlanExercise]

    public init(exercises: [PlanExercise] = PlanExercise.bundled) {
        self.exercises = exercises
    }

    public func proposal(for request: PlanRequest, avoiding: Set<String>) -> PlanProposal {
        var request = request
        request.daysPerWeek = min(max(request.daysPerWeek, 2), 6)
        request.minutesPerWorkout = request.minutesPerWorkout < 38 ? 30 : request.minutesPerWorkout < 53 ? 45 : 60

        let templates = PlanDayTemplate.week(for: request)
        var week = PlanWeek(request: request, templates: templates, exercises: usable(for: request, avoiding: avoiding))
        week.fill()

        let days = zip(templates, week.days).map { template, slots in
            PlanProposal.Day(name: template.name, exercises: slots
                // The position in the template breaks ties, which `sorted` alone would not promise to keep.
                .enumerated()
                .sorted { (order($0.element.exercise), $0.offset) < (order($1.element.exercise), $1.offset) }
                .map { prescription(for: $0.element, request: request) })
        }
        return PlanProposal(
            name: name(for: request), request: request, days: days, reducedMuscles: week.reducedMuscles
        )
    }

    /// Exercises that could replace this one, best first: the same movement, then the same muscles.
    /// In place of a stable exercise, stable ones come first: a leg press should not lead to a front squat.
    public func alternatives(for exerciseID: String, equipment: Set<Equipment>, avoiding: Set<String>) -> [String] {
        guard let original = exercises.first(where: { $0.id == exerciseID }) else { return [] }
        let others = exercises.filter {
            $0.id != exerciseID && !avoiding.contains($0.id) && $0.isPossible(with: equipment)
        }
        func stableFirst(_ group: [PlanExercise]) -> [PlanExercise] {
            original.isStable ? group.filter(\.isStable) + group.filter { !$0.isStable } : group
        }
        let samePattern = others.filter { $0.pattern == original.pattern }
        return (stableFirst(samePattern.filter { $0.direct == original.direct })
            + stableFirst(samePattern.filter { $0.direct != original.direct })
            + stableFirst(others.filter { $0.pattern != original.pattern && $0.direct == original.direct }))
            .map(\.id)
    }

    /// Hard sets per muscle in a week. A set counts fully for a muscle it trains directly and half for one that
    /// helps. Exercises the builder does not know are left out.
    public static func weeklySets(
        in proposal: PlanProposal, exercises: [PlanExercise] = PlanExercise.bundled
    ) -> [PlanMuscle: Double] {
        let known = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var sets: [PlanMuscle: Double] = [:]
        for planned in proposal.days.flatMap(\.exercises) {
            guard let exercise = known[planned.exerciseID] else { continue }
            for muscle in exercise.direct { sets[muscle, default: 0] += Double(planned.sets) }
            for muscle in exercise.secondary { sets[muscle, default: 0] += Double(planned.sets) / 2 }
        }
        return sets
    }

    // MARK: - Choosing

    /// What this request can use, best first.
    private func usable(for request: PlanRequest, avoiding: Set<String>) -> [PlanExercise] {
        let beginner = request.experience == .beginner
        func rank(_ exercise: PlanExercise, at position: Int) -> (Int, Int, Int, Int) {
            // Unloaded versions of loaded movements are a fallback. Core and pull-ups are hard enough as they are.
            let fallback = exercise.equipment == [.bodyweight]
                && exercise.pattern != .core && exercise.pattern != .verticalPull
            let strength = request.goal == .getStronger
            return (
                fallback ? 1 : 0, beginner && !exercise.isStable ? 1 : 0,
                strength && !exercise.isMainLift ? 1 : 0, position
            )
        }
        return exercises
            .filter { !avoiding.contains($0.id) && $0.isPossible(with: request.equipment) }
            // A beginner with dumbbells gets their back work from rows rather than pull-ups they may not manage.
            .filter { !(beginner && $0.isDemanding && $0.pattern == .verticalPull && request.equipment.contains(.dumbbell)) }
            .enumerated()
            .sorted { rank($0.element, at: $0.offset) < rank($1.element, at: $1.offset) }
            .map(\.element)
    }

    // MARK: - Writing it down

    /// Where an exercise goes in a workout: heavy barbell lifts, then the other hard work, core last.
    private func order(_ exercise: PlanExercise) -> Int {
        if exercise.isMainLift && exercise.equipment == [.barbell] { return 0 }
        return switch exercise.pattern {
        case .squat, .hinge: 1
        case .hipThrust, .singleLeg: 2
        case .verticalPull where exercise.isDemanding: 2
        case .horizontalPush, .verticalPush, .horizontalPull, .verticalPull: 3
        case .chestFly, .kneeExtension, .kneeFlexion, .hipExtension, .hipAbduction,
             .lateralRaise, .rearDelt, .elbowFlexion, .elbowExtension: 4
        case .calfRaise: 5
        case .core: 6
        }
    }

    private func prescription(for slot: PlanWeek.Slot, request: PlanRequest) -> PlanProposal.Exercise {
        let reps = reps(for: slot.exercise, request: request)
        return PlanProposal.Exercise(
            exerciseID: slot.exercise.id, sets: slot.sets, repsLower: reps.lowerBound, repsUpper: reps.upperBound
        )
    }

    private func reps(for exercise: PlanExercise, request: PlanRequest) -> ClosedRange<Int> {
        // Pull-ups and the like are heavy whatever else is around.
        if exercise.isDemanding { return 5...10 }
        // Light weight works if the sets are hard, and hard takes more reps.
        if request.equipment.isSubset(of: [.bands, .bodyweight]) { return 12...20 }
        // With a barbell around, only barbell lifts go really heavy.
        let isHeavy = exercise.isMainLift
            && (exercise.equipment.contains(.barbell) || !request.equipment.contains(.barbell))
        if request.goal == .getStronger, isHeavy {
            return request.experience == .beginner ? 5...8 : 3...6
        }
        let isSmall = switch exercise.pattern {
        case .squat, .hinge, .hipThrust, .singleLeg,
             .horizontalPush, .verticalPush, .horizontalPull, .verticalPull: false
        default: true
        }
        return request.goal == .buildMuscle && isSmall ? 10...15 : 8...12
    }

    private func name(for request: PlanRequest) -> String {
        let goal = switch request.goal {
        case .buildMuscle: String(localized: "Build Muscle", bundle: .module)
        case .getStronger: String(localized: "Get Stronger", bundle: .module)
        case .generalFitness: String(localized: "General Fitness", bundle: .module)
        }
        let focus: String? = switch request.focus {
        case .balanced: nil
        case .hourglass: String(localized: "Hourglass", bundle: .module)
        case .glutesAndLegs: String(localized: "Glutes & Legs", bundle: .module)
        case .upperBody: String(localized: "Upper Body", bundle: .module)
        }
        guard let focus else { return goal }
        return String(localized: "\(goal): \(focus)", bundle: .module)
    }
}
