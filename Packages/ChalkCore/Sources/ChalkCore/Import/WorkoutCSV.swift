import Foundation
import SwiftData

/// Writes every set to a CSV file that spreadsheet programs can open.
///
/// One line per set, separated by commas, in UTF-8. Workouts without sets have no line. Columns:
/// - `workout_title`, `started_at`, `ended_at` (ISO 8601 with the UTC offset; no end while in progress), `workout_notes`
/// - `exercise_number` counts from 1 within the workout. `exercise`, `exercise_id`, `exercise_notes`
/// - `superset` is the same number for exercises done together, and empty otherwise
/// - `set_number` counts from 1. `set_type` is `working`, `warmUp`, `drop` or `failure`
/// - `weight_kg`, `weight_lb`, `reps`, `duration_seconds`, `distance_meters`, `rpe`
/// - `completed_at` is empty for a set that was never ticked off
enum WorkoutCSV {
    static let columns = [
        "workout_title", "started_at", "ended_at", "workout_notes",
        "exercise_number", "exercise", "exercise_id", "exercise_notes", "superset",
        "set_number", "set_type", "weight_kg", "weight_lb", "reps", "duration_seconds", "distance_meters", "rpe",
        "completed_at",
    ]

    static func data(for backup: ChalkBackup, timeZone: TimeZone = .current) -> Data {
        let style = Date.ISO8601FormatStyle(timeZone: timeZone)
            .year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .colon)
        // Excel needs the byte-order mark to read accents correctly.
        var text = "\u{FEFF}" + columns.joined(separator: ",") + "\r\n"
        for workout in backup.workouts {
            let supersets = supersetNumbers(workout)
            let start = [
                safe(workout.title), workout.startedAt.formatted(style), workout.endedAt?.formatted(style) ?? "",
                safe(workout.notes),
            ].joined(separator: ",")
            for (index, exercise) in workout.exercises.enumerated() {
                let superset = exercise.supersetID.flatMap { supersets[$0] }.map { String($0) } ?? ""
                let middle = [
                    String(index + 1), safe(exercise.exerciseName), safe(exercise.exerciseID), safe(exercise.notes), superset,
                ].joined(separator: ",")
                for (setIndex, set) in exercise.sets.enumerated() {
                    let end = [
                        String(setIndex + 1), safe(set.kindRaw), number(set.weightKilograms),
                        number(set.weightKilograms.map(WeightUnit.pounds.value(fromKilograms:))),
                        set.reps.map { String($0) } ?? "", number(set.durationSeconds), number(set.distanceMeters),
                        number(set.rpe), set.completedAt?.formatted(style) ?? "",
                    ].joined(separator: ",")
                    text += "\(start),\(middle),\(end)\r\n"
                }
            }
        }
        return Data(text.utf8)
    }

    private static func supersetNumbers(_ workout: ChalkBackup.WorkoutRecord) -> [UUID: Int] {
        var numbers: [UUID: Int] = [:]
        for id in workout.exercises.compactMap(\.supersetID) where numbers[id] == nil { numbers[id] = numbers.count + 1 }
        return numbers
    }

    /// Up to three decimals, always with a point.
    private static func number(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "" }
        let rounded = (value * 1000).rounded() / 1000
        return Int(exactly: rounded).map { String($0) } ?? String(rounded)
    }

    /// Spreadsheets run text that starts like a formula, so such text gets a leading apostrophe.
    static func safe(_ text: String) -> String {
        var text = text
        if let first = text.unicodeScalars.first(where: { !$0.properties.isWhitespace }), "=+-@＝＋－＠".unicodeScalars.contains(first) {
            text = "'" + text
        } else if let first = text.unicodeScalars.first, "\t\r\n".unicodeScalars.contains(first) {
            text = "'" + text
        }
        guard text.unicodeScalars.contains(where: { "\",;\t\r\n".unicodeScalars.contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
