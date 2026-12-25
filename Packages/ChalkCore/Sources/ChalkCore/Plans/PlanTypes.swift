import Foundation

public enum PlanGoal: String, Codable, Sendable, CaseIterable, Identifiable {
    case buildMuscle, getStronger, generalFitness
    public var id: Self { self }
}

/// What a plan puts extra work into, on top of training the whole body.
public enum PlanFocus: String, Codable, Sendable, CaseIterable, Identifiable {
    case balanced, hourglass, glutesAndLegs, upperBody
    public var id: Self { self }

    public var muscles: Set<PlanMuscle> {
        switch self {
        case .balanced: []
        case .hourglass: [.glutes, .sideShoulders, .upperBack, .lats]
        case .glutesAndLegs: [.glutes, .quads, .hamstrings]
        case .upperBody: [.chest, .upperBack, .lats, .sideShoulders]
        }
    }
}

public enum PlanExperience: String, Codable, Sendable, CaseIterable, Identifiable {
    case beginner, experienced
    public var id: Self { self }
}

/// The muscles a plan balances. Finer than `Muscle` where plans need it: the catalog has one value for shoulders.
public enum PlanMuscle: String, Codable, Sendable, CaseIterable, Identifiable {
    case quads, hamstrings, glutes, calves, chest, upperBack, lats, frontShoulders, sideShoulders, biceps, triceps, core
    public var id: Self { self }
}

/// The answers a plan is built from.
public struct PlanRequest: Codable, Hashable, Sendable {
    public var goal = PlanGoal.buildMuscle
    public var focus = PlanFocus.balanced
    /// 2 to 6.
    public var daysPerWeek = 3
    /// 30, 45 or 60.
    public var minutesPerWorkout = 45
    public var experience = PlanExperience.beginner
    /// Bodyweight exercises are always possible.
    public var equipment: Set<Equipment> = [.barbell, .dumbbell, .machine, .cable]

    public init() {}
}

/// A plan the builder suggests. Plain values: nothing is stored until `PlanStore` saves it.
public struct PlanProposal: Hashable, Sendable {
    public var name: String
    public var request: PlanRequest
    public var days: [Day]
    /// Muscles that get fewer weekly sets than intended because the workouts would be too long, or because
    /// no exercise fits the equipment. The user is told.
    public var reducedMuscles: [PlanMuscle]

    public struct Day: Identifiable, Hashable, Sendable {
        public var id = UUID()
        public var name: String
        public var exercises: [Exercise]

        public init(name: String, exercises: [Exercise]) {
            self.name = name
            self.exercises = exercises
        }
    }

    public struct Exercise: Identifiable, Hashable, Sendable {
        public var id = UUID()
        public var exerciseID: String
        public var sets: Int
        public var repsLower: Int
        public var repsUpper: Int

        public init(exerciseID: String, sets: Int, repsLower: Int, repsUpper: Int) {
            self.exerciseID = exerciseID
            self.sets = sets
            self.repsLower = repsLower
            self.repsUpper = repsUpper
        }
    }

    public init(name: String, request: PlanRequest, days: [Day], reducedMuscles: [PlanMuscle] = []) {
        self.name = name
        self.request = request
        self.days = days
        self.reducedMuscles = reducedMuscles
    }
}
