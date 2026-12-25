import ChalkCore
import Foundation
import Yams

extension OpenSetPlan {
    /// Reads an OpenSet program or workout, in YAML or JSON, and checks it like any received plan.
    /// Throws a `TransferError`. `languages` are the user's, best first, for names given in several.
    public static func decode(_ data: Data, languages: [String]) throws -> PlanFile {
        guard !data.isEmpty else { throw TransferError.empty }
        guard data.count <= PlanFile.Limit.bytes else { throw TransferError.planTooLarge }
        guard let text = String(data: data, encoding: .utf8) else { throw TransferError.damaged }
        let node = try YAMLDocument.read(text)
        guard case .mapping = node else { throw TransferError.unknownFile }
        var reader = OpenSetReader(languages: languages)
        return try reader.plan(OpenSetFields(node)).checked()
    }
}

struct OpenSetReader {
    let languages: [String]
    /// What `x_exercises` says, by ID.
    private var described: [String: OpenSetFields] = [:]
    var exercises = ExerciseResolver()

    init(languages: [String]) {
        self.languages = languages
    }

    mutating func plan(_ root: OpenSetFields) throws -> PlanFile {
        let type = try root.text("type") ?? ""
        try checkVersion(root.text("openset_version"))
        guard OpenSetPlan.planTypes.contains(type) else { throw TransferError.unknownFile }

        for node in try root.list("x_exercises") {
            let fields = try OpenSetFields(node)
            guard let id = try fields.text("id") else { continue }
            if described[id] == nil { described[id] = fields }
        }

        let workouts: [Node]
        if type == "program" {
            let phases = try root.list("phases")
            guard !phases.isEmpty else { throw TransferError.damaged }
            workouts = try phases.flatMap { try OpenSetFields($0).list("workouts") }
        } else {
            workouts = []
        }
        guard workouts.count <= PlanFile.Limit.days else { throw TransferError.planTooLarge }
        // A single workout is a plan with one day.
        let days = try type == "program" ? workouts.map { try day(OpenSetFields($0)) } : [day(root)]

        let id = try root.text("id").flatMap { $0.isEmpty ? nil : $0 }
        return PlanFile(
            sharedID: id.map { UUID(uuidString: $0) ?? ExerciseResolver.stableID($0) } ?? UUID(),
            name: try root.localized("name", languages: languages) ?? "",
            request: answers(try? root.fields("app_chalk_request")),
            days: days, customExercises: exercises.custom)
    }

    private func checkVersion(_ version: String?) throws {
        guard let version else { throw TransferError.unknownFile }
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, let major = Int(parts[0]), major >= 1 else { throw TransferError.damaged }
        guard major == 1 else { throw TransferError.newerPlan }
    }

    private mutating func day(_ workout: OpenSetFields) throws -> PlanFile.Day {
        let library = try workout.fields("library")?.text("id")
        var result: [PlanFile.Exercise] = []
        var supersets = 0
        for block in try workout.list("blocks") {
            for node in try OpenSetFields(block).list("series") {
                let series = try OpenSetFields(node)
                let members = try series.list("exercises")
                var superset: Int?
                if try (series.text("execution_mode") ?? "SEQUENTIAL") != "SEQUENTIAL", members.count > 1 {
                    supersets += 1
                    superset = supersets
                }
                let rounds = try rounds(series, members: members)
                for member in members {
                    guard result.count < PlanFile.Limit.exercisesPerDay else { throw TransferError.planTooLarge }
                    var exercise = try exercise(OpenSetFields(member), library: library, rounds: rounds)
                    exercise.superset = superset
                    result.append(exercise)
                }
            }
        }
        return PlanFile.Day(
            name: try workout.localized("name", languages: languages) ?? "",
            notes: try workout.text("note") ?? "", exercises: result)
    }

    /// How often each set is done, when the series says so and each of its exercises has one set.
    private func rounds(_ series: OpenSetFields, members: [Node]) throws -> Int {
        guard let rounds = try series.fields("rounds"), try rounds.text("type") == "fixed",
              let count = try rounds.number("value")
        else { return 1 }
        guard count >= 0 else { throw TransferError.damaged }
        guard count > 1,
              try members.allSatisfy({ try OpenSetFields($0).list("sets").count == 1 })
        else { return 1 }
        guard count <= Double(PlanFile.Limit.setsPerExercise) else { throw TransferError.planTooLarge }
        return Int(count)
    }

    private mutating func exercise(
        _ fields: OpenSetFields, library: String?, rounds: Int
    ) throws -> PlanFile.Exercise {
        let nodes = try fields.list("sets")
        guard nodes.count <= PlanFile.Limit.setsPerExercise else { throw TransferError.planTooLarge }
        var dimensions: Set<String> = []
        let sets = try nodes.map { try set(OpenSetFields($0), dimensions: &dimensions) }

        let id = try fields.text("exercise_id").flatMap { $0.isEmpty ? nil : $0 }
        let about = id.flatMap { described[$0] }
        let name = try about?.localized("name", languages: languages)
            ?? fields.localized("name", languages: languages)
        guard id != nil || name?.allSatisfy(\.isWhitespace) == false else { throw TransferError.damaged }
        let resolved = try exercises.resolve(
            id: id, name: name, library: library, dimensions: dimensions, about: about)
        return PlanFile.Exercise(
            exerciseID: resolved.id, name: resolved.name, notes: try fields.text("note") ?? "",
            sets: rounds == 1 ? sets : sets.flatMap { Array(repeating: $0, count: rounds) })
    }

    private func answers(_ fields: OpenSetFields?) -> PlanRequest? {
        // Answers this version can't read cost only the answers, not the plan.
        guard let fields else { return nil }
        guard let goal = (try? fields.text("goal")).flatMap({ $0 }).flatMap(PlanGoal.init),
              let focus = (try? fields.text("focus")).flatMap({ $0 }).flatMap(PlanFocus.init),
              let days = (try? fields.text("daysPerWeek")).flatMap({ $0 }).flatMap(Int.init),
              let minutes = (try? fields.text("minutesPerWorkout")).flatMap({ $0 }).flatMap(Int.init),
              let experience = (try? fields.text("experience")).flatMap({ $0 }).flatMap(PlanExperience.init),
              let listed = try? fields.list("equipment")
        else { return nil }
        let equipment = listed.compactMap { $0.text.flatMap(Equipment.init) }
        guard equipment.count == listed.count else { return nil }
        var request = PlanRequest()
        request.goal = goal
        request.focus = focus
        request.daysPerWeek = days
        request.minutesPerWorkout = minutes
        request.experience = experience
        request.equipment = Set(equipment)
        return request
    }
}
