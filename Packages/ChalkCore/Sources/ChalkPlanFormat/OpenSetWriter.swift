import ChalkCore
import Foundation

extension OpenSetPlan {
    static let guide = "Workout plan in OpenSet 1.4, written as YAML. Guide: https://github.com/BitForger/openset-yaml"

    /// Throws a `TransferError` rather than write a file that could not be opened.
    public static func encode(_ file: PlanFile) throws -> Data {
        let data = Data(YAMLWriter.text(try OpenSetWriter(file.checked()).document(), comment: guide).utf8)
        guard data.count <= PlanFile.Limit.bytes else { throw TransferError.planTooLarge }
        return data
    }
}

private struct OpenSetWriter {
    let file: PlanFile
    private let custom: [String: PlanFile.CustomExercise]
    /// Whether any set needs the extension that says how it counts.
    private var usesSetType = false

    init(_ file: PlanFile) {
        self.file = file
        custom = Dictionary(file.customExercises.map { ($0.exerciseID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func document() -> [(String, YAMLTree)] {
        var writer = self
        // OpenSet has no way to say that a day is empty.
        let workouts = file.days.filter { !$0.exercises.isEmpty }.map { writer.workout($0) }
        var extensions = ["x_exercises"]
        if writer.usesSetType { extensions.append("x_set_type") }
        if file.request != nil { extensions.append("app_chalk_request") }

        var document: [(String, YAMLTree)] = [
            ("openset_version", .string("1.4")),
            ("type", .string("program")),
            ("id", .string(file.sharedID.uuidString.lowercased())),
            ("name", .string(file.name)),
            ("x_extensions", .sequence(extensions.map(YAMLTree.string))),
            ("phases", .sequence([.mapping([("name", .string(file.name)), ("workouts", .sequence(workouts))])])),
            ("x_exercises", .sequence(exercises())),
        ]
        if let request = file.request { document.append(("app_chalk_request", answers(request))) }
        return document
    }

    private mutating func workout(_ day: PlanFile.Day) -> YAMLTree {
        // Neighbours with the same superset number go together, and so do neighbours without a superset.
        var groups: [[PlanFile.Exercise]] = []
        var isSuperset: [Bool] = []
        for (index, exercise) in day.exercises.enumerated() {
            let previous = index > 0 ? day.exercises[index - 1] : nil
            let next = index + 1 < day.exercises.count ? day.exercises[index + 1] : nil
            let grouped = exercise.superset != nil
                && (previous?.superset == exercise.superset || next?.superset == exercise.superset)
            let joins = previous != nil && isSuperset.last == grouped
                && (!grouped || previous?.superset == exercise.superset)
            if joins {
                groups[groups.count - 1].append(exercise)
            } else {
                groups.append([exercise])
                isSuperset.append(grouped)
            }
        }
        let series = zip(groups, isSuperset).map { group, grouped in
            let mode = !grouped ? "SEQUENTIAL" : group.count == 2 ? "SUPERSET" : "CIRCUIT"
            return YAMLTree.mapping([
                ("execution_mode", .string(mode)),
                ("exercises", .sequence(group.map { exercise($0) })),
            ])
        }

        var workout: [(String, YAMLTree)] = []
        if !day.name.isEmpty { workout.append(("name", .string(day.name))) }
        if !day.notes.isEmpty { workout.append(("note", .string(day.notes))) }
        workout.append(("library", .mapping([("id", .string(ExerciseResolver.catalogLibrary))])))
        workout.append(("blocks", .sequence([.mapping([("series", .sequence(series))])])))
        return .mapping(workout)
    }

    private mutating func exercise(_ exercise: PlanFile.Exercise) -> YAMLTree {
        // OpenSet wants at least one set.
        let sets = exercise.sets.isEmpty ? [PlanFile.PlanSet()] : exercise.sets
        var result: [(String, YAMLTree)] = [("exercise_id", .string(exercise.exerciseID))]
        if !exercise.notes.isEmpty { result.append(("note", .string(exercise.notes))) }
        let tracking = custom[exercise.exerciseID].flatMap { TrackingStyle(rawValue: $0.tracking) }
            ?? ExerciseCatalog.bundled[exercise.exerciseID]?.tracking
        result.append(("sets", .sequence(sets.map { set($0, tracking: tracking) })))
        return .mapping(result)
    }

    private mutating func set(_ set: PlanFile.PlanSet, tracking: TrackingStyle?) -> YAMLTree {
        var targets: [(String, YAMLTree)] = []
        // Zero is no target.
        let reps = [set.repsLower, set.repsUpper].compactMap { $0 }.filter { $0 > 0 }
        if let lower = reps.min(), let upper = reps.max() {
            targets.append(("reps", lower == upper
                ? .mapping([("type", .string("fixed")), ("value", .number(lower))])
                : .mapping([("type", .string("range")), ("min", .number(lower)), ("max", .number(upper))])))
        }
        for (name, amount, unit) in [("duration", set.durationSeconds, "s"), ("distance", set.distanceMeters, "m")] {
            guard let amount, amount > 0 else { continue }
            targets.append((name, .mapping([("type", .string("fixed")), ("value", .number(amount)), ("unit", .string(unit))])))
        }
        if targets.isEmpty {
            var open: [(String, YAMLTree)] = [("type", .string("min")), ("value", .number(1))]
            let name: String
            switch tracking {
            case .duration: (name, open) = ("duration", open + [("unit", .string("s"))])
            case .distanceAndDuration: (name, open) = ("distance", open + [("unit", .string("m"))])
            default: name = "reps"
            }
            targets.append((name, .mapping(open)))
        }

        var result: [(String, YAMLTree)] = [("dimensions", .sequence(targets.map { .string($0.0) }))]
        result += targets
        if let kind = OpenSetPlan.setKinds.first(where: { $0.kind.rawValue == set.kind }) {
            usesSetType = true
            // An object, because OpenSet's validator refuses plain text here.
            result.append(("x_set_type", .mapping([("type", .string("fixed")), ("value", .string(kind.name))])))
        }
        return .mapping(result)
    }

    /// Every exercise the days use, once. OpenSet lets an exercise have an ID or a name, not both.
    private func exercises() -> [YAMLTree] {
        var seen: Set<String> = []
        return file.days.flatMap(\.exercises).filter { seen.insert($0.exerciseID).inserted }.map { exercise in
            var result: [(String, YAMLTree)] = [("id", .string(exercise.exerciseID))]
            guard let made = custom[exercise.exerciseID] else {
                // A name is required, so an ID stands in for a missing one.
                let name = exercise.name.isEmpty ? exercise.exerciseID : exercise.name
                return .mapping(result + [("name", .string(name))])
            }
            result.append(("name", .string(made.name)))
            if !made.instructions.isEmpty { result.append(("instructions", .string(made.instructions))) }
            for (key, words) in [("primary_muscles", made.primaryMuscles), ("secondary_muscles", made.secondaryMuscles)] {
                let muscles = ExerciseResolver.muscles(words)
                if !muscles.isEmpty { result.append((key, .sequence(muscles.map(YAMLTree.string)))) }
            }
            result.append(("equipment", .string(ExerciseResolver.equipment(made.equipment))))
            result.append(("tracking", .string(ExerciseResolver.tracking(made.tracking))))
            return .mapping(result)
        }
    }

    private func answers(_ request: PlanRequest) -> YAMLTree {
        var result: [(String, YAMLTree)] = [
            ("goal", .string(request.goal.rawValue)),
            ("focus", .string(request.focus.rawValue)),
            ("daysPerWeek", .number(request.daysPerWeek)),
            ("minutesPerWorkout", .number(request.minutesPerWorkout)),
            ("experience", .string(request.experience.rawValue)),
        ]
        let equipment = request.equipment.map(\.rawValue).sorted()
        if !equipment.isEmpty { result.append(("equipment", .sequence(equipment.map(YAMLTree.string)))) }
        return .mapping(result)
    }
}
