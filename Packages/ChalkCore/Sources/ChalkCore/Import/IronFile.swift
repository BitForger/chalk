import Foundation

/// Reads `.ironbackup` files, versions 1 to 3, written by the open-source app Iron.
///
/// The file is JSON with ISO 8601 dates and weights in kilograms. Version 1 has no workout IDs,
/// version 2 adds them, and version 3 adds workout plans. Exercises are identified by UUID.
enum IronFile {
    static let newestVersion = 3

    struct Header: Decodable {
        let version: Int?
    }

    private struct File: Decodable {
        let customExercises: [Exercise]
        let workoutPlans: [Plan]?
        let workouts: [Session]
    }

    private struct Exercise: Decodable {
        let uuid: UUID
        let title: String
        let primer: String?
        let primary: [String]?
        let secondary: [String]?
        let equipment: [String]?
        let steps: [String]?
        let tips: [String]?
    }

    private struct Session: Decodable, Equatable {
        let uuid: UUID?
        let title: String?
        let comment: String?
        let start: Date
        let end: Date
        let routineUuid: UUID?
        let exercises: [Entry]?
    }

    private struct Plan: Decodable {
        let title: String?
        let routines: [Template]?
    }

    private struct Template: Decodable {
        let uuid: UUID?
        let title: String?
        let comment: String?
        let exercises: [Entry]?
    }

    /// Workouts and routines describe an exercise the same way.
    private struct Entry: Decodable, Equatable {
        let exerciseUuid: UUID?
        let exerciseName: String?
        let comment: String?
        let sets: [Row]?
    }

    private struct Row: Decodable, Equatable {
        let repetitions: Int?
        let weight: Double?
        let rpe: Double?
        let tag: String?
        let comment: String?
        let minTargetRepetitions: Int?
        let maxTargetRepetitions: Int?
        let minRepetitions: Int?
        let maxRepetitions: Int?
    }

    static func read(_ data: Data) throws -> ImportedHistory {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data) else { throw TransferError.damaged }
        if let version = header.version, version > newestVersion { throw TransferError.newerVersion(app: "Iron") }
        guard let file = try? decoder.decode(File.self, from: data) else { throw TransferError.damaged }

        var reader = Reader()
        for exercise in file.customExercises { reader.add(exercise) }
        for plan in file.workoutPlans ?? [] { reader.add(plan) }
        for session in file.workouts { reader.add(session) }
        reader.history.detectTracking()
        return reader.history
    }

    private struct Reader {
        var history = ImportedHistory(source: .iron)
        private var exerciseKeys: Set<String> = []
        private var sessions: [String: [Session]] = [:]

        init() {}

        mutating func add(_ exercise: Exercise) {
            let key = exercise.uuid.uuidString
            guard exerciseKeys.insert(key).inserted else { return }
            var result = ImportedExercise(id: key, name: exercise.title.trimmed, customID: "custom.\(key)")
            if result.name.isEmpty { result.name = IronFile.unnamed }
            result.isUserDefined = true
            result.primaryMuscles = IronFile.muscles(exercise.primary)
            result.secondaryMuscles = IronFile.muscles(exercise.secondary)
            result.equipment = (exercise.equipment ?? []).lazy.compactMap { IronFile.equipment[$0.lowercased()] }.first ?? .other
            let text = [exercise.primer].compactMap(\.self) + (exercise.steps ?? []) + (exercise.tips ?? [])
            result.instructions = text.map(\.trimmed).filter { !$0.isEmpty }.joined(separator: "\n")
            history.exercises.append(result)
        }

        mutating func add(_ plan: Plan) {
            for (index, template) in (plan.routines ?? []).enumerated() {
                let title = template.title.trimmedOrNil ?? String(localized: "Routine \(index + 1)", bundle: .module)
                let id = template.uuid ?? UUID()
                history.routines.append(ImportedRoutine(
                    id: id, name: [plan.title.trimmedOrNil, title].compactMap(\.self).joined(separator: ": "),
                    notes: template.comment.trimmedOrNil ?? "",
                    entries: (template.exercises ?? []).map { entry($0) }))
            }
        }

        mutating func add(_ session: Session) {
            let base = session.uuid.map { "iron:\($0.uuidString)" }
                ?? "iron:\(Int(session.start.timeIntervalSince1970))-\(Int(session.end.timeIntervalSince1970))"
            // Iron does not check that IDs are unique. Drop exact copies, and keep anything that differs.
            let earlier = sessions[base, default: []]
            if earlier.contains(session) {
                history.skipped[.repeated, default: []].append(history.workouts.count + 1)
                return
            }
            sessions[base, default: []].append(session)
            history.workouts.append(ImportedWorkout(
                importID: earlier.isEmpty ? base : "\(base)#\(earlier.count + 1)",
                title: session.title.trimmedOrNil ?? "", notes: session.comment.trimmedOrNil ?? "",
                startedAt: session.start, endedAt: max(session.start, session.end),
                routineID: session.routineUuid, entries: (session.exercises ?? []).map { entry($0) }))
        }

        private mutating func entry(_ entry: Entry) -> ImportedEntry {
            let name = entry.exerciseName.trimmedOrNil
            let key = entry.exerciseUuid?.uuidString ?? "name:\(name ?? "")"
            if exerciseKeys.insert(key).inserted {
                history.exercises.append(ImportedExercise(
                    id: key, name: name ?? IronFile.unnamed,
                    customID: "custom.\(entry.exerciseUuid?.uuidString ?? UUID().uuidString)",
                    catalogID: IronExercises.catalogIDs[key]))
            }
            let rows = entry.sets ?? []
            // Chalk has no notes on single sets, so they move to the exercise.
            let comments = rows.enumerated().compactMap { index, row in
                row.comment.trimmedOrNil.map { String(localized: "Set \(index + 1): \($0)", bundle: .module) }
            }
            var result = ImportedEntry(exerciseKey: key)
            result.notes = ([entry.comment.trimmedOrNil].compactMap(\.self) + comments).joined(separator: "\n")
            result.sets = rows.map { row in
                ImportedSet(
                    kind: row.tag == "dropSet" ? .drop : row.tag == "failure" ? .failure : .working,
                    weightKilograms: row.weight, reps: row.repetitions,
                    targetRepsLower: row.minTargetRepetitions ?? row.minRepetitions,
                    targetRepsUpper: row.maxTargetRepetitions ?? row.maxRepetitions,
                    rpe: row.rpe)
            }
            return result
        }
    }

    private static var unnamed: String { String(localized: "Unnamed Exercise", bundle: .module) }

    private static func muscles(_ names: [String]?) -> [Muscle] {
        var result: [Muscle] = []
        for muscle in (names ?? []).compactMap({ anatomy[$0.lowercased()] }) where !result.contains(muscle) {
            result.append(muscle)
        }
        return result
    }

    private static let anatomy: [String: Muscle] = [
        "abdominals": .abdominals, "obliques": .abdominals, "biceps brachii": .biceps, "deltoid": .shoulders,
        "erector spinae": .lowerBack, "gastrocnemius": .calves, "soleus": .calves, "glutaeus maximus": .glutes,
        "ischiocrural muscles": .hamstrings, "latissimus dorsi": .lats, "pectoralis major": .chest,
        "quadriceps": .quadriceps, "trapezius": .traps, "triceps brachii": .triceps,
    ]

    private static let equipment: [String: Equipment] = [
        "barbell": .barbell, "dumbbell": .dumbbell, "machine": .machine, "cable": .cable, "body": .bodyweight,
    ]
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension String? {
    /// The text without surrounding space, or `nil` if nothing is left.
    var trimmedOrNil: String? {
        guard let text = self?.trimmed, !text.isEmpty else { return nil }
        return text
    }
}
