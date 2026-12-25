import ChalkCore
import CryptoKit
import Foundation

/// Decides which exercise a file means, and collects the ones Chalk has to make.
struct ExerciseResolver {
    private(set) var custom: [PlanFile.CustomExercise] = []
    private var made: Set<String> = []

    mutating func resolve(
        id: String?, name: String?, library: String?, dimensions: Set<String>, about: OpenSetFields?
    ) throws -> (id: String, name: String) {
        let catalog = ExerciseCatalog.bundled
        if let id {
            if let known = catalog[id] { return (id, name ?? known.name) }
            if id.hasPrefix("custom.") {
                try add(id, name: name, about: about)
                return (id, name ?? "")
            }
            if library == nil || library == "openset-default", let ours = Self.openSetLibrary[id] ?? nil,
               let known = catalog[ours] {
                return (ours, known.name)
            }
        }
        let best = name.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 } ?? (id ?? "").replacingOccurrences(of: "_", with: " ")
        if let known = Self.byName[Self.folded(best)] { return (known.id, known.name) }
        // From a newer catalog. The ID is kept, so that an update brings the exercise back.
        if let id, library == Self.catalogLibrary { return (id, best) }

        // By name, because apps reuse short IDs such as "ex1" for different exercises.
        let ownID = "custom." + Self.stableID(best.lowercased()).uuidString
        if made.insert(ownID).inserted {
            let tracking: TrackingStyle = dimensions.contains("distance") ? .distanceAndDuration
                : dimensions.contains("duration") || dimensions.contains("duration_per_side") ? .duration
                : .weightAndReps
            custom.append(PlanFile.CustomExercise(
                exerciseID: ownID, name: best, equipment: Equipment.other.rawValue, tracking: tracking.rawValue))
        }
        return (ownID, best)
    }

    /// An exercise the sender made, when the file describes it.
    private mutating func add(_ id: String, name: String?, about: OpenSetFields?) throws {
        guard let about, about["tracking"] != nil || about["equipment"] != nil, made.insert(id).inserted else { return }
        guard custom.count < PlanFile.Limit.customExercises else { throw TransferError.planTooLarge }
        custom.append(PlanFile.CustomExercise(
            exerciseID: id, name: name ?? "", instructions: try about.text("instructions") ?? "",
            primaryMuscles: Self.muscles(try about.list("primary_muscles").compactMap(\.text)),
            secondaryMuscles: Self.muscles(try about.list("secondary_muscles").compactMap(\.text)),
            equipment: Self.equipment(try about.text("equipment")),
            tracking: Self.tracking(try about.text("tracking"))))
    }

    /// Words this version doesn't know are not passed on: the muscle is left out, the equipment is "other".
    static func muscles(_ words: [String]) -> [String] {
        var seen: Set<String> = []
        return words.filter { Muscle(rawValue: $0) != nil && seen.insert($0).inserted }
    }

    static func equipment(_ word: String?) -> String {
        (word.flatMap(Equipment.init) ?? .other).rawValue
    }

    static func tracking(_ word: String?) -> String {
        (word.flatMap(TrackingStyle.init) ?? .weightAndReps).rawValue
    }

    /// The same UUID every time for the same text, so that an update is recognized.
    static func stableID(_ text: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(text.utf8)).prefix(16))
        // Marked as a UUID made by the app's own rule (version 8).
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    private static func folded(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// The library Chalk's catalog comes from, as named in a file.
    static let catalogLibrary = "free-exercise-db"

    private static let byName = Dictionary(
        ExerciseCatalog.bundled.exercises.map { (folded($0.name), $0) }, uniquingKeysWith: { first, _ in first })

    /// OpenSet's own library of 50, and the catalog exercise that means the same. Nil where none does:
    /// the name is then tried, and failing that the exercise comes in as the user's own.
    static let openSetLibrary: [String: String?] = [
        "back_squat": "Barbell_Squat",
        "front_squat": "Front_Barbell_Squat",
        "goblet_squat": "Goblet_Squat",
        "bodyweight_squat": "Bodyweight_Squat",
        "leg_press": "Leg_Press",
        "wall_sit": nil,
        "deadlift": "Barbell_Deadlift",
        "romanian_deadlift": "Romanian_Deadlift",
        "hip_thrust": "Barbell_Hip_Thrust",
        // The catalog only has the one-arm swing.
        "kettlebell_swing": nil,
        // The catalog's lunges walk or carry weights.
        "lunge": nil,
        "bulgarian_split_squat": nil,
        "step_up": nil,
        "calf_raise": nil,
        "bench_press": "Barbell_Bench_Press_-_Medium_Grip",
        "incline_bench_press": "Barbell_Incline_Bench_Press_-_Medium_Grip",
        "dumbbell_bench_press": "Dumbbell_Bench_Press",
        "push_up": "Pushups",
        "dip": "Dips_-_Triceps_Version",
        "overhead_press": "Standing_Military_Press",
        "lateral_raise": "Side_Lateral_Raise",
        "pull_up": "Pullups",
        "chin_up": "Chin-Up",
        "lat_pulldown": "Wide-Grip_Lat_Pulldown",
        "barbell_row": "Bent_Over_Barbell_Row",
        "dumbbell_row": "One-Arm_Dumbbell_Row",
        "seated_row": "Seated_Cable_Rows",
        "inverted_row": "Inverted_Row",
        "bicep_curl": "Dumbbell_Bicep_Curl",
        "tricep_pushdown": "Triceps_Pushdown",
        "tricep_extension": "Standing_Dumbbell_Triceps_Extension",
        "leg_curl": "Lying_Leg_Curls",
        "leg_extension": "Leg_Extensions",
        "plank": "Plank",
        "side_plank": "Side_Bridge",
        "crunch": "Crunches",
        "sit_up": "Sit-Up",
        "leg_raise": nil,
        "farmer_carry": "Farmers_Walk",
        "sled_push": "Sled_Push",
        "box_jump": "Front_Box_Jump",
        "burpee": "Burpees",
        "run": "Running_Outdoor",
        "sprint": "Sprints",
        "treadmill": "Running_Treadmill",
        "rowing_machine": "Rowing_Stationary",
        "stationary_bike": "Bicycling_Stationary",
        "jump_rope": "Rope_Jumping",
        // The catalog only has single strokes.
        "swimming": nil,
        "elliptical": "Elliptical_Trainer",
    ]
}
