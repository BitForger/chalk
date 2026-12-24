import ChalkCore
import Foundation

/// The values being edited for a new or existing custom exercise.
struct ExerciseDraft: Identifiable, Equatable {
    let id = UUID()
    /// Empty for a new exercise.
    let exerciseID: String
    var name: String
    var primaryMuscles: [Muscle]
    var secondaryMuscles: [Muscle]
    var equipment: Equipment
    var tracking: TrackingStyle
    var instructions: String

    init(name: String = "") {
        self.init(editing: ExerciseDefinition(id: "", name: name, equipment: .barbell))
    }

    init(editing exercise: ExerciseDefinition) {
        exerciseID = exercise.id
        name = exercise.name
        primaryMuscles = exercise.primaryMuscles
        secondaryMuscles = exercise.secondaryMuscles
        equipment = exercise.equipment
        tracking = exercise.tracking
        instructions = exercise.instructions.joined(separator: "\n")
    }

    var isNew: Bool { exerciseID.isEmpty }
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isValid: Bool { !trimmedName.isEmpty }

    var definition: ExerciseDefinition {
        let instructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        return ExerciseDefinition(
            id: exerciseID, name: trimmedName, primaryMuscles: primaryMuscles,
            secondaryMuscles: secondaryMuscles.filter { !primaryMuscles.contains($0) },
            equipment: equipment, tracking: tracking,
            instructions: instructions.isEmpty ? [] : [instructions], isCustom: true)
    }

    /// Another exercise with the same name, ignoring case and accents. Hidden ones count too.
    func duplicate(in library: ExerciseLibrary) -> ExerciseDefinition? {
        let name = trimmedName
        guard !name.isEmpty else { return nil }
        return library.all.first {
            $0.id != exerciseID
                && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }
}
