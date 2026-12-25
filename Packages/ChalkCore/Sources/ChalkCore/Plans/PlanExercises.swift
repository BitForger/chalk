import Foundation

extension Equipment {
    /// What plans count this as. They only ask about machines, and a gym with those has plate-loaded ones too.
    var planKind: Equipment { self == .plateLoaded ? .machine : self }
}

/// A catalog exercise the plan builder knows enough about to put in a plan.
///
/// Hand-picked, because the catalog's muscle tags are too coarse to choose from and many of its entries
/// are obscure. Some real needs cannot be written as `Equipment`, so plans assume them:
/// - A bench (and, for barbell lifts, a rack or stands) for presses, hip thrusts and supported rows.
/// - A bar to hang from for pull-ups, chin-ups and hanging leg raises, and a low bar in a rack for
///   inverted rows. These count as bodyweight, or a bodyweight plan could not train pulling at all.
/// - A box, step or chair for step-ups and bench dips; something to hold the feet for the floor glute-ham
///   raise; a smooth floor and a towel for hamstring slides.
/// - Something to anchor a band to.
public struct PlanExercise: Identifiable, Hashable, Sendable {
    /// The movement an exercise trains. Exercises with the same pattern can stand in for each other.
    public enum Pattern: String, Sendable, CaseIterable {
        case squat, hinge, hipThrust, singleLeg
        case horizontalPush, verticalPush, horizontalPull, verticalPull
        case chestFly, kneeExtension, kneeFlexion, hipExtension, hipAbduction, calfRaise
        case lateralRaise, rearDelt, elbowFlexion, elbowExtension, core
    }

    /// The catalog ID.
    public let id: String
    public let pattern: Pattern
    /// Everything needed at once.
    public let equipment: Set<Equipment>
    /// Other equipment that does the job just as well, such as a dumbbell for a goblet squat.
    public let alternativeEquipment: Set<Equipment>?
    public let direct: Set<PlanMuscle>
    public let secondary: Set<PlanMuscle>
    /// Machine, supported or simple: a good first choice for a beginner.
    public let isStable: Bool
    /// A big lift worth training heavy when the goal is strength.
    public let isMainLift: Bool
    /// A bodyweight move so hard that a high rep target would be out of reach.
    public let isDemanding: Bool

    public init(
        id: String, pattern: Pattern, equipment: Set<Equipment>, alternativeEquipment: Set<Equipment>? = nil,
        direct: Set<PlanMuscle>, secondary: Set<PlanMuscle> = [],
        isStable: Bool = false, isMainLift: Bool = false, isDemanding: Bool = false
    ) {
        self.id = id
        self.pattern = pattern
        self.equipment = equipment
        self.alternativeEquipment = alternativeEquipment
        self.direct = direct
        self.secondary = secondary
        self.isStable = isStable
        self.isMainLift = isMainLift
        self.isDemanding = isDemanding
    }

    /// Whether it can be done with this equipment. Bodyweight is always there.
    public func isPossible(with available: Set<Equipment>) -> Bool {
        let owned = available.union([.bodyweight])
        return equipment.isSubset(of: owned) || alternativeEquipment?.isSubset(of: owned) == true
    }
}
