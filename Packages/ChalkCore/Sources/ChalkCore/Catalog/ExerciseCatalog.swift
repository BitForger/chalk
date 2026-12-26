import Foundation

/// The built-in exercises, read once from the bundled free-exercise-db file.
public struct ExerciseCatalog: Sendable {
    public static let bundled = ExerciseCatalog()

    public let exercises: [ExerciseDefinition]
    private let byID: [String: ExerciseDefinition]

    public init(exercises: [ExerciseDefinition]) {
        self.exercises = exercises
        byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private init() {
        // The file ships inside the app and a test decodes it, so failing here means a broken build.
        guard let url = Bundle.module.url(forResource: "exercises", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: data)
        else { preconditionFailure("The bundled exercise catalog is missing or unreadable") }
        self.init(exercises: entries.map(\.definition))
    }

    public subscript(id: String) -> ExerciseDefinition? { byID[id] }

    private struct Entry: Decodable {
        let id: String
        let name: String
        let alternateNames: [String]?
        let force: String?
        let equipment: Equipment?
        let plates: ExerciseDefinition.CatalogPlates?
        let category: String
        let primaryMuscles: [Muscle]
        let secondaryMuscles: [Muscle]
        let instructions: [String]

        var tracking: TrackingStyle {
            if category == "cardio" { return .distanceAndDuration }
            if category == "stretching" || force == "static" { return .duration }
            return equipment == .bodyweight ? .bodyweightReps : .weightAndReps
        }

        var definition: ExerciseDefinition {
            var definition = ExerciseDefinition(
                id: id, name: name, primaryMuscles: primaryMuscles, secondaryMuscles: secondaryMuscles,
                equipment: equipment ?? .other, tracking: tracking, instructions: instructions
            )
            definition.alternateNames = alternateNames ?? []
            definition.catalogPlates = plates
            return definition
        }
    }
}
