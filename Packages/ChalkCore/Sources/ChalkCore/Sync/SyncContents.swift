import CryptoKit
import Foundation

/// What a document holds, in the one form that is encoded: the same item always gives the same bytes.
enum SyncContents {
    case workout(Workout)
    case routine(ChalkBackup.RoutineRecord)
    case plan(Plan)
    case customExercise(ChalkBackup.CustomExerciseRecord)
    case preference(ChalkBackup.PreferenceRecord)
    case avoidedExercise(ChalkBackup.AvoidedRecord)

    /// A finished workout with what is stored apart from it.
    struct Workout: Codable {
        var workout: ChalkBackup.WorkoutRecord
        var steadiness: [ChalkBackup.SteadinessRecord]
        var adjustment: ChalkBackup.AdjustmentRecord?
    }

    struct Plan: Codable {
        var plan: ChalkBackup.PlanRecord
        var review: ChalkBackup.ReviewRecord?
    }

    var key: SyncKey {
        switch self {
        case .workout(let contents): .workout(contents.workout.id)
        case .routine(let record): .routine(record.id)
        case .plan(let contents): .plan(contents.plan.id)
        case .customExercise(let record): .customExercise(record.exerciseID)
        case .preference(let record): .preference(record.exerciseID)
        case .avoidedExercise(let record): .avoidedExercise(record.exerciseID)
        }
    }

    // MARK: The one form

    /// Children in a total order, since equal `sortIndex` values must not change the bytes, and nothing that
    /// the item does not own.
    var normalized: SyncContents {
        switch self {
        case .workout(var contents):
            let id = contents.workout.id
            contents.workout.exercises.sort { ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id) }
            for index in contents.workout.exercises.indices {
                contents.workout.exercises[index].sets.sort { ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id) }
            }
            let exercises = Set(contents.workout.exercises.map(\.id))
            var answered: Set<UUID> = []
            contents.steadiness = contents.steadiness
                .filter { exercises.contains($0.workoutExerciseID) }
                .sorted { ($0.answeredAt, $0.isSteady ? 1 : 0) > ($1.answeredAt, $1.isSteady ? 1 : 0) }
                .filter { answered.insert($0.workoutExerciseID).inserted }
                .sorted { $0.workoutExerciseID < $1.workoutExerciseID }
            contents.adjustment?.workoutID = id
            // Nothing can be put back into a finished workout.
            contents.adjustment?.removedData = nil
            return .workout(contents)
        case .routine(var record):
            record.exercises.sort { ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id) }
            for index in record.exercises.indices {
                record.exercises[index].sets.sort { ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id) }
            }
            return .routine(record)
        case .plan(var contents):
            contents.review?.planID = contents.plan.id
            return .plan(contents)
        case .customExercise, .preference, .avoidedExercise:
            return self
        }
    }

    // MARK: JSON

    func encoded() throws -> Data {
        let encoder = ChalkBackup.encoder
        return switch self {
        case .workout(let value): try encoder.encode(value)
        case .routine(let value): try encoder.encode(value)
        case .plan(let value): try encoder.encode(value)
        case .customExercise(let value): try encoder.encode(value)
        case .preference(let value): try encoder.encode(value)
        case .avoidedExercise(let value): try encoder.encode(value)
        }
    }

    init(kind: SyncKey.Kind, data: Data) throws {
        let decoder = ChalkBackup.decoder
        self = switch kind {
        case .workout: .workout(try decoder.decode(Workout.self, from: data))
        case .routine: .routine(try decoder.decode(ChalkBackup.RoutineRecord.self, from: data))
        case .plan: .plan(try decoder.decode(Plan.self, from: data))
        case .customExercise: .customExercise(try decoder.decode(ChalkBackup.CustomExerciseRecord.self, from: data))
        case .preference: .preference(try decoder.decode(ChalkBackup.PreferenceRecord.self, from: data))
        case .avoidedExercise: .avoidedExercise(try decoder.decode(ChalkBackup.AvoidedRecord.self, from: data))
        }
    }

    static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
