import Foundation

/// Finds the catalog exercise with the same meaning as a name from another app.
///
/// It would rather find nothing than the wrong exercise: names match only if they hold exactly the same words,
/// in any order, as a name or other name in the catalog, or are in a hand-checked list. The user can correct every
/// match before importing.
struct ExerciseMatcher {
    private let byID: [String: ExerciseDefinition]
    private let customByName: [String: [ExerciseDefinition]]
    private let byWords: [Set<String>: [ExerciseDefinition]]
    private let byOtherWords: [Set<String>: [ExerciseDefinition]]
    private let catalog: ExerciseCatalog

    init(catalog: ExerciseCatalog, custom: [ExerciseDefinition]) {
        self.catalog = catalog
        byID = Dictionary(custom.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        customByName = Dictionary(grouping: custom, by: { $0.name.trimmed.lowercased() })
        byWords = Dictionary(grouping: catalog.exercises, by: { Self.words($0.name) })
        byOtherWords = Dictionary(
            catalog.exercises.flatMap { exercise in Set(exercise.alternateNames.map(Self.words)).map { ($0, [exercise]) } },
            uniquingKeysWith: +)
    }

    func match(_ exercise: ImportedExercise) -> ExerciseDefinition? {
        if let id = exercise.catalogID, let known = catalog[id] { return known }
        if let same = byID[exercise.customID] ?? customByName[exercise.name.trimmed.lowercased()]?.first(where: exercise.fits) {
            return same
        }
        if exercise.isUserDefined { return nil }
        let words = Self.words(exercise.name)
        let sameWords = byWords[words, default: []]
        let alsoCalled = byOtherWords[words, default: []]
        guard let found = sameWords.count == 1 ? sameWords[0]
                : Self.aliases[words].flatMap({ catalog[$0] }) ?? (alsoCalled.count == 1 ? alsoCalled[0] : nil),
              // Matching a plank counted in reps to one timed in seconds would hide the reps.
              exercise.fits(found)
        else { return nil }
        return found
    }

    /// The words of a name without case, accents, punctuation or plural endings.
    static func words(_ name: String) -> Set<String> {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return Set(folded.split { !$0.isLetter && !$0.isNumber }.flatMap { word -> [String] in
            switch word {
            case "fly", "flye", "flys", "flyes", "flies": return ["fly"]
            case "pullup", "pullups": return ["pull", "up"]
            case "pushup", "pushups": return ["push", "up"]
            case "chinup", "chinups": return ["chin", "up"]
            case "situp", "situps": return ["sit", "up"]
            default:
                if word.hasSuffix("ches") { return [String(word.dropLast(2))] }
                return [word.count > 2 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : String(word)]
            }
        })
    }

    /// Common names in Strong, Hevy and Fitbod that use other words than the catalog.
    static let aliases: [Set<String>: String] = Dictionary(
        aliasNames.map { (words($0.0), $0.1) }, uniquingKeysWith: { first, _ in first })

    static let aliasNames: [(String, String)] = [
        ("Bench Press (Barbell)", "Barbell_Bench_Press_-_Medium_Grip"),
        ("Incline Bench Press (Barbell)", "Barbell_Incline_Bench_Press_-_Medium_Grip"),
        ("Incline Bench Press (Dumbbell)", "Incline_Dumbbell_Press"),
        ("Chest Press (Machine)", "Machine_Bench_Press"),
        ("Incline Chest Press (Machine)", "Leverage_Incline_Chest_Press"),
        ("Chest Fly (Dumbbell)", "Dumbbell_Flyes"),
        ("Incline Chest Fly (Dumbbell)", "Incline_Dumbbell_Flyes"),
        ("Chest Fly (Machine)", "Butterfly"),
        ("Pec Deck (Machine)", "Butterfly"),
        ("Butterfly (Pec Deck)", "Butterfly"),
        ("Cable Fly Crossovers", "Cable_Crossover"),
        ("Chest Dip", "Dips_-_Chest_Version"),
        ("Triceps Dip", "Dips_-_Triceps_Version"),
        ("Overhead Press (Barbell)", "Standing_Military_Press"),
        ("Strict Military Press (Barbell)", "Standing_Military_Press"),
        ("Overhead Press (Dumbbell)", "Standing_Dumbbell_Press"),
        ("Seated Overhead Press (Barbell)", "Seated_Barbell_Military_Press"),
        ("Seated Overhead Press (Dumbbell)", "Seated_Dumbbell_Press"),
        ("Shoulder Press (Machine)", "Machine_Shoulder_Military_Press"),
        ("Arnold Press", "Arnold_Dumbbell_Press"),
        ("Push Press (Barbell)", "Push_Press"),
        ("Lateral Raise (Dumbbell)", "Side_Lateral_Raise"),
        ("Face Pull (Cable)", "Face_Pull"),
        ("Reverse Fly (Machine)", "Reverse_Machine_Flyes"),
        ("Rear Delt Reverse Fly (Machine)", "Reverse_Machine_Flyes"),
        ("Upright Row (Dumbbell)", "Standing_Dumbbell_Upright_Row"),
        ("Front Squat (Barbell)", "Front_Barbell_Squat"),
        ("Goblet Squat (Kettlebell)", "Goblet_Squat"),
        ("Hack Squat (Machine)", "Hack_Squat"),
        ("Leg Press (Machine)", "Leg_Press"),
        ("Leg Extension (Machine)", "Leg_Extensions"),
        ("Lying Leg Curl (Machine)", "Lying_Leg_Curls"),
        ("Seated Leg Curl (Machine)", "Seated_Leg_Curl"),
        ("Standing Leg Curl (Machine)", "Standing_Leg_Curl"),
        ("Hip Adductor (Machine)", "Thigh_Adductor"),
        ("Hip Adduction (Machine)", "Thigh_Adductor"),
        ("Hip Abductor (Machine)", "Thigh_Abductor"),
        ("Hip Abduction (Machine)", "Thigh_Abductor"),
        ("Seated Calf Raise (Machine)", "Seated_Calf_Raise"),
        ("Standing Calf Raise (Machine)", "Standing_Calf_Raises"),
        ("Romanian Deadlift (Barbell)", "Romanian_Deadlift"),
        ("Sumo Deadlift (Barbell)", "Sumo_Deadlift"),
        ("Straight Leg Deadlift (Barbell)", "Stiff-Legged_Barbell_Deadlift"),
        ("Straight Leg Deadlift", "Stiff-Legged_Barbell_Deadlift"),
        ("Rack Pull (Barbell)", "Rack_Pulls"),
        ("Good Morning (Barbell)", "Good_Morning"),
        ("Back Extension", "Hyperextensions_Back_Extensions"),
        ("Back Extension (Hyperextension)", "Hyperextensions_Back_Extensions"),
        ("Bent Over Row (Dumbbell)", "Bent_Over_Two-Dumbbell_Row"),
        ("Bent Over One Arm Row (Dumbbell)", "One-Arm_Dumbbell_Row"),
        ("Bent Over Row - Underhand (Barbell)", "Reverse_Grip_Bent-Over_Rows"),
        ("T Bar Row", "T-Bar_Row_with_Handle"),
        ("Pendlay Row (Barbell)", "Pendlay_Row"),
        ("Meadows Rows (Barbell)", "Meadows_Row"),
        ("Belt Squat (Machine)", "Belt_Squat"),
        ("Pendulum Squat (Machine)", "Pendulum_Squat"),
        ("Pause Squat (Barbell)", "Pause_Squat"),
        ("Push Up (Knees)", "Kneeling_Push-Up"),
        ("Seated Row (Cable)", "Seated_Cable_Rows"),
        ("Seated Cable Row - V Grip (Cable)", "Seated_Cable_Rows"),
        ("Lat Pulldown", "Wide-Grip_Lat_Pulldown"),
        ("Lat Pulldown (Cable)", "Wide-Grip_Lat_Pulldown"),
        ("Lat Pulldown - Wide Grip (Cable)", "Wide-Grip_Lat_Pulldown"),
        ("Lat Pulldown - Close Grip (Cable)", "V-Bar_Pulldown"),
        ("Single Arm Lat Pulldown", "One_Arm_Lat_Pulldown"),
        ("Single Arm Lat Pulldown (Cable)", "One_Arm_Lat_Pulldown"),
        ("Lat Pulldown - Underhand (Cable)", "Underhand_Cable_Pulldowns"),
        ("Bicep Curl (Barbell)", "Barbell_Curl"),
        ("Bicep Curl (Cable)", "Standing_Biceps_Cable_Curl"),
        ("EZ Bar Biceps Curl", "EZ-Bar_Curl"),
        ("Hammer Curl (Dumbbell)", "Hammer_Curls"),
        ("Concentration Curl (Dumbbell)", "Concentration_Curls"),
        ("Triceps Pushdown (Cable - Straight Bar)", "Triceps_Pushdown"),
        ("Triceps Pushdown (Cable)", "Triceps_Pushdown"),
        ("Triceps Rope Pushdown", "Triceps_Pushdown_-_Rope_Attachment"),
        ("Ab Wheel", "Ab_Roller"),
        ("Side Plank", "Side_Bridge"),
        ("Clean and Jerk (Barbell)", "Clean_and_Jerk"),
        ("Clean (Barbell)", "Clean"),
        ("Power Clean (Barbell)", "Power_Clean"),
        ("Hang Clean (Barbell)", "Hang_Clean"),
        ("Snatch (Barbell)", "Snatch"),
        ("Power Snatch (Barbell)", "Power_Snatch"),
        ("Hang Snatch (Barbell)", "Hang_Snatch"),
        ("Split Jerk (Barbell)", "Split_Jerk"),
        ("Running", "Running_Outdoor"),
        ("Walking", "Walking_Outdoor"),
        ("Cycling", "Bicycling"),
        ("Cycling (Indoor)", "Bicycling_Stationary"),
        ("Rowing (Machine)", "Rowing_Stationary"),
        ("Rowing Machine", "Rowing_Stationary"),
        ("Jump Rope", "Rope_Jumping"),
        // Fitbod
        ("Dip", "Parallel_Bar_Dip"),
        ("Cable Row", "Seated_Cable_Rows"),
        ("Cable Rope Tricep Extension", "Triceps_Pushdown_-_Rope_Attachment"),
        ("Machine Fly", "Butterfly"),
        ("Deadlift", "Barbell_Deadlift"),
        ("Machine Row", "Seated_Machine_Row"),
        ("Dumbbell Row", "One-Arm_Dumbbell_Row"),
        ("Front Squat", "Front_Barbell_Squat"),
        ("Close-Grip Bench Press", "Close-Grip_Barbell_Bench_Press"),
        ("Hammerstrength Chest Press", "Leverage_Chest_Press"),
        ("Hammerstrength High Row", "Leverage_High_Row"),
        ("Hammerstrength Shoulder Press", "Leverage_Shoulder_Press"),
        ("Machine Tricep Dip", "Dip_Machine"),
        ("Reverse Grip Pull Down", "Underhand_Cable_Pulldowns"),
        ("Reverse Grip Barbell Bent Over Row", "Reverse_Grip_Bent-Over_Rows"),
        ("Meadow Landmine Row", "Meadows_Row"),
        ("Bayesian Bicep Curl", "Bayesian_Curl"),
        ("Landmine Core Rotation", "Landmine_180s"),
    ]
}
