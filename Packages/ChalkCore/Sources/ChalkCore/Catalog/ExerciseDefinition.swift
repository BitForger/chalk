import Foundation

public enum Muscle: String, Codable, Sendable, CaseIterable, Identifiable {
    case abdominals, abductors, adductors, biceps, calves, chest, forearms, glutes, hamstrings, lats
    case lowerBack = "lower back"
    case middleBack = "middle back"
    case neck, quadriceps, shoulders, traps, triceps
    public var id: Self { self }

    public var name: String {
        switch self {
        case .abdominals: String(localized: "Abs", bundle: .module)
        case .abductors: String(localized: "Abductors", bundle: .module)
        case .adductors: String(localized: "Adductors", bundle: .module)
        case .biceps: String(localized: "Biceps", bundle: .module)
        case .calves: String(localized: "Calves", bundle: .module)
        case .chest: String(localized: "Chest", bundle: .module)
        case .forearms: String(localized: "Forearms", bundle: .module)
        case .glutes: String(localized: "Glutes", bundle: .module)
        case .hamstrings: String(localized: "Hamstrings", bundle: .module)
        case .lats: String(localized: "Lats", bundle: .module)
        case .lowerBack: String(localized: "Lower Back", bundle: .module)
        case .middleBack: String(localized: "Middle Back", bundle: .module)
        case .neck: String(localized: "Neck", bundle: .module)
        case .quadriceps: String(localized: "Quads", bundle: .module)
        case .shoulders: String(localized: "Shoulders", bundle: .module)
        case .traps: String(localized: "Traps", bundle: .module)
        case .triceps: String(localized: "Triceps", bundle: .module)
        }
    }
}

public enum Equipment: String, Codable, Sendable, CaseIterable, Identifiable {
    case barbell, dumbbell, machine
    case plateLoaded = "plate-loaded machine"
    case cable
    case kettlebell = "kettlebells"
    case ezBar = "e-z curl bar"
    case bodyweight = "body only"
    case bands
    case medicineBall = "medicine ball"
    case exerciseBall = "exercise ball"
    case foamRoller = "foam roll"
    case other
    public var id: Self { self }

    public var name: String {
        switch self {
        case .barbell: String(localized: "Barbell", bundle: .module)
        case .dumbbell: String(localized: "Dumbbell", bundle: .module)
        case .machine: String(localized: "Machine", bundle: .module)
        case .plateLoaded: String(localized: "Plate-Loaded Machine", bundle: .module)
        case .cable: String(localized: "Cable", bundle: .module)
        case .kettlebell: String(localized: "Kettlebell", bundle: .module)
        case .ezBar: String(localized: "EZ Bar", bundle: .module)
        case .bodyweight: String(localized: "Bodyweight", bundle: .module)
        case .bands: String(localized: "Bands", bundle: .module)
        case .medicineBall: String(localized: "Medicine Ball", bundle: .module)
        case .exerciseBall: String(localized: "Exercise Ball", bundle: .module)
        case .foamRoller: String(localized: "Foam Roller", bundle: .module)
        case .other: String(localized: "Other", bundle: .module)
        }
    }

    /// How its exercises take plates, unless the catalog says otherwise.
    var usualPlateLoading: PlateLoading? {
        switch self {
        case .barbell, .ezBar: .bar
        case .plateLoaded: .sides
        default: nil
        }
    }
}

/// How an exercise is loaded with plates.
public enum PlateLoading: String, Sendable {
    /// A bar with plates on both ends.
    case bar
    /// The bar of a Smith machine. Loaded like any bar, but what it weighs depends on the machine.
    case smith
    /// A machine with plates on both sides and no bar.
    case sides
    /// One stack of plates, not split in two, as on a sled or a T-bar row.
    case single
}

/// Which numbers a set of this exercise records.
public enum TrackingStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case weightAndReps
    /// Reps, with optional added weight.
    case bodyweightReps
    case duration
    case distanceAndDuration
    public var id: Self { self }
}

/// One exercise, built-in or custom, in the form the whole app uses.
public struct ExerciseDefinition: Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var primaryMuscles: [Muscle]
    public var secondaryMuscles: [Muscle]
    public var equipment: Equipment
    public var tracking: TrackingStyle
    public var instructions: [String]
    public var isCustom: Bool
    /// Other common names for the same exercise, set by the catalog.
    public internal(set) var alternateNames: [String] = []
    /// Set by the catalog where the equipment alone would give the wrong answer.
    var catalogPlates: CatalogPlates?

    public var allNames: [String] { [name] + alternateNames }

    enum CatalogPlates: String, Decodable, Sendable { case bar, smith, sides, single, none }

    /// `nil` when it takes no plates, as with a weight stack.
    public var plateLoading: PlateLoading? {
        guard tracking == .weightAndReps else { return nil }
        guard let catalogPlates else { return equipment.usualPlateLoading }
        // "none" is not a loading style, so it comes out as nil.
        return PlateLoading(rawValue: catalogPlates.rawValue)
    }

    public init(
        id: String, name: String, primaryMuscles: [Muscle] = [], secondaryMuscles: [Muscle] = [],
        equipment: Equipment = .other, tracking: TrackingStyle = .weightAndReps,
        instructions: [String] = [], isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.equipment = equipment
        self.tracking = tracking
        self.instructions = instructions
        self.isCustom = isCustom
    }
}

extension ExerciseDefinition {
    init(_ custom: CustomExercise) {
        self.init(
            id: custom.exerciseID, name: custom.name,
            primaryMuscles: custom.primaryMusclesRaw.compactMap(Muscle.init),
            secondaryMuscles: custom.secondaryMusclesRaw.compactMap(Muscle.init),
            equipment: Equipment(rawValue: custom.equipmentRaw) ?? .other,
            tracking: TrackingStyle(rawValue: custom.trackingRaw) ?? .weightAndReps,
            instructions: custom.instructions.isEmpty ? [] : [custom.instructions],
            isCustom: true
        )
    }
}
