import ChalkCore
import Foundation

extension Equipment {
    var exerciseSymbol: String {
        switch self {
        case .barbell, .ezBar: "figure.strengthtraining.traditional"
        case .dumbbell: "dumbbell.fill"
        case .machine: "gearshape.2.fill"
        case .plateLoaded: "circle.circle"
        case .cable: "point.bottomleft.forward.to.point.topright.scurvepath"
        case .kettlebell: "figure.cross.training"
        case .bodyweight: "figure.stand"
        case .bands: "figure.flexibility"
        case .medicineBall: "basketball.fill"
        case .exerciseBall: "circle.fill"
        case .foamRoller: "cylinder.fill"
        case .other: "figure.mixed.cardio"
        }
    }
}

extension TrackingStyle {
    var exerciseTrackingTitle: String {
        switch self {
        case .weightAndReps: String(localized: "Weight & Reps")
        case .bodyweightReps: String(localized: "Bodyweight Reps")
        case .duration: String(localized: "Time")
        case .distanceAndDuration: String(localized: "Distance & Time")
        }
    }
}

extension [Muscle] {
    var muscleNames: String { map(\.name).formatted(.list(type: .and, width: .narrow)) }
}

extension ExerciseDefinition {
    var alternateNameList: String { alternateNames.formatted(.list(type: .and, width: .narrow)) }

    /// `nil` when it has no other names.
    var alsoCalled: String? {
        alternateNames.isEmpty ? nil : String(localized: "Also called \(alternateNameList)")
    }

    /// Instructions one step at a time. Custom exercises store theirs as a single text with line breaks.
    var steps: [String] {
        instructions
            .flatMap { $0.split(whereSeparator: \.isNewline) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
