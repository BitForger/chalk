import ChalkCore
import Foundation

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
