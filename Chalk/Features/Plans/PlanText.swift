import ChalkCore
import SwiftUI

extension PlanGoal {
    var title: LocalizedStringKey {
        switch self {
        case .buildMuscle: "Build Muscle"
        case .getStronger: "Get Stronger"
        case .generalFitness: "General Fitness"
        }
    }
}

extension PlanFocus {
    var title: LocalizedStringKey {
        switch self {
        case .balanced: "Balanced"
        case .hourglass: "Hourglass"
        case .glutesAndLegs: "Glutes & Legs"
        case .upperBody: "Upper Body"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .balanced: "Every muscle gets a fair share."
        case .hourglass: "Builds glutes, shoulders and upper back. Ab exercises don’t shrink your waist."
        case .glutesAndLegs: "Extra work for glutes and thighs. Everything else still gets trained."
        case .upperBody: "Extra work for chest, back and shoulders. Legs still get trained."
        }
    }
}

extension PlanExperience {
    var title: LocalizedStringKey {
        switch self {
        case .beginner: "New to lifting"
        case .experienced: "Experienced"
        }
    }
}

extension PlanMilestone {
    /// "8 weeks in, 26 workouts done."
    var summary: LocalizedStringKey {
        weeks > 0
            ? "^[\(weeks) week](inflect: true) in, ^[\(workouts) workout](inflect: true) done."
            : "^[\(workouts) workout](inflect: true) done."
    }
}

extension PlanMuscle {
    /// Lower case, to sit inside a sentence.
    var sentenceName: String {
        switch self {
        case .quads: String(localized: "quads")
        case .hamstrings: String(localized: "hamstrings")
        case .glutes: String(localized: "glutes")
        case .calves: String(localized: "calves")
        case .chest: String(localized: "chest")
        case .upperBack: String(localized: "upper back")
        case .lats: String(localized: "lats")
        case .frontShoulders: String(localized: "front shoulders")
        case .sideShoulders: String(localized: "side shoulders")
        case .biceps: String(localized: "biceps")
        case .triceps: String(localized: "triceps")
        case .core: String(localized: "abs")
        }
    }
}

extension PlanProposal {
    /// One calm sentence or two about what the plan could not fit, or `nil`.
    func shortfall(builder: PlanBuilder = PlanBuilder(), avoiding: Set<String>) -> String? {
        guard !reducedMuscles.isEmpty else { return nil }
        // If even the longest week falls short, time is not what is missing.
        var longest = request
        longest.daysPerWeek = 6
        longest.minutesPerWorkout = 60
        let stillShort = Set(builder.proposal(for: longest, avoiding: avoiding).reducedMuscles)
        let needsEquipment = stillShort.isSuperset(of: reducedMuscles)

        let minutes = request.minutesPerWorkout
        let what: String = switch reducedMuscles.count {
        case ...3:
            String(localized: "At \(minutes) minutes, there’s less work for \(reducedMuscles.map(\.sentenceName).formatted(.list(type: .and))).")
        case 4...5:
            String(localized: "At \(minutes) minutes, several muscles get less work than ideal.")
        default:
            String(localized: "At \(minutes) minutes, most muscles get less work than ideal.")
        }
        let advice = needsEquipment
            ? String(localized: "More equipment would help.")
            : String(localized: "Add a day or more time to make room.")
        return "\(what) \(advice)"
    }
}
