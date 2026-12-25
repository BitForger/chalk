import ChalkCore
import ChalkPlanFormat
import Foundation
import Testing

let planID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
let sledID = "custom.00000000-0000-0000-0000-000000000001"

func set(
    _ kind: SetKind = .working, reps: ClosedRange<Int>? = nil, seconds: Double? = nil, meters: Double? = nil
) -> PlanFile.PlanSet {
    PlanFile.PlanSet(
        kind: kind.rawValue, repsLower: reps?.lowerBound, repsUpper: reps?.upperBound,
        durationSeconds: seconds, distanceMeters: meters)
}

func exercise(
    _ id: String, superset: Int? = nil, notes: String = "", sets: [PlanFile.PlanSet] = [set(reps: 5...5)]
) -> PlanFile.Exercise {
    PlanFile.Exercise(
        exerciseID: id, name: ExerciseCatalog.bundled[id]?.name ?? "Sled Push", superset: superset,
        notes: notes, sets: sets)
}

let sled = PlanFile.CustomExercise(
    exerciseID: sledID, name: "Sled Push", instructions: "Stay low.", primaryMuscles: ["quadriceps"],
    equipment: "other", tracking: "distanceAndDuration")

/// The plan `PlanFileTests` builds: a superset, a warm-up, a range, notes and a custom exercise.
let strongLegs = PlanFile(
    sharedID: planID, name: "Strong Legs", request: PlanRequest(),
    days: [
        .init(name: "Lower", notes: "Warm up first.", exercises: [
            exercise("Barbell_Squat", superset: 1, notes: "Below parallel.",
                     sets: [set(.warmUp, reps: 5...5), set(reps: 6...10)]),
            exercise("Plank", superset: 1, sets: [set(seconds: 45)]),
        ]),
        .init(name: "Conditioning", exercises: [exercise(sledID, sets: [set(meters: 20)])]),
    ],
    customExercises: [sled])

func yaml(_ file: PlanFile) throws -> String {
    String(decoding: try OpenSetPlan.encode(file), as: UTF8.self)
}

func read(_ text: String, languages: [String] = ["en-US"]) throws -> PlanFile {
    try OpenSetPlan.decode(Data(text.utf8), languages: languages)
}

/// A program with one workout holding one series of these exercises, written as flow YAML.
func program(_ series: String, extra: String = "") throws -> PlanFile {
    try read("""
        openset_version: "1.4"
        type: program
        name: P
        phases: [{name: P, workouts: [{name: D, blocks: [{series: [\(series)]}]}]}]
        \(extra)
        """)
}
