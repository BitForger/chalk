import Foundation

extension PlanGoal {
    /// The rep range to start from for an exercise added to a routine. `nil` when it does not count reps.
    /// The same numbers a plan for this goal would use, as far as the exercise is known to plans.
    public func reps(for definition: ExerciseDefinition, experience: PlanExperience) -> ClosedRange<Int>? {
        guard definition.tracking == .weightAndReps || definition.tracking == .bodyweightReps else { return nil }
        guard let known = Self.known[definition.id] else {
            let small: Set<Muscle> = [.abdominals, .abductors, .adductors, .biceps, .calves, .forearms, .neck, .triceps]
            let isSmall = !definition.primaryMuscles.isEmpty && small.isSuperset(of: definition.primaryMuscles)
            return reps(isHeavy: false, isSmall: isSmall, experience: experience)
        }
        if known.isDemanding { return 5...10 }
        // Light weight works if the sets are hard, and hard takes more reps.
        if known.equipment.isSubset(of: [.bands, .bodyweight]) { return 12...20 }
        return reps(
            isHeavy: known.isMainLift && known.equipment.contains(.barbell), isSmall: known.isSmall,
            experience: experience)
    }

    private static let known = Dictionary(
        PlanExercise.bundled.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// - Parameters:
    ///   - isHeavy: A big lift that is trained heavy when the goal is strength.
    ///   - isSmall: It trains a single joint, such as a curl.
    func reps(isHeavy: Bool, isSmall: Bool, experience: PlanExperience) -> ClosedRange<Int> {
        switch self {
        case .getStronger where isHeavy: experience == .beginner ? 5...8 : 3...6
        case .buildMuscle where isSmall: 10...15
        default: 8...12
        }
    }
}

extension PlanExercise {
    /// Whether it trains a single joint, such as a curl.
    var isSmall: Bool {
        switch pattern {
        case .squat, .hinge, .hipThrust, .singleLeg,
             .horizontalPush, .verticalPush, .horizontalPull, .verticalPull: false
        default: true
        }
    }
}
