import Foundation

/// A file the user chose, read and checked.
public enum TransferFile: Sendable {
    case backup(ChalkBackup)
    case history(ImportedHistory)

    /// Works out what the file is from its contents, since names and types get lost when files are shared.
    /// - Parameters:
    ///   - weightUnit: Used where a CSV file does not say its unit. See `ImportedHistory.needsWeightUnit`.
    public static func read(
        _ data: Data, weightUnit: WeightUnit? = nil, distanceUnit: DistanceUnit? = nil,
        timeZone: TimeZone = .current, locale: Locale = .current
    ) throws -> TransferFile {
        let isBlank: (UInt8) -> Bool = { [0x20, 0x09, 0x0A, 0x0D].contains($0) }
        let start = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data[...]
        guard let first = start.first(where: { !isBlank($0) }) else { throw TransferError.empty }
        guard first == UInt8(ascii: "{") else {
            let reader = CSVWorkoutReader(
                weightUnit: weightUnit, distanceUnit: distanceUnit, timeZone: timeZone, locale: locale)
            return .history(try reader.read(data))
        }
        let json = Data(start)
        guard let keys = try? JSONDecoder().decode(Keys.self, from: json) else { throw TransferError.damaged }
        if keys.format != nil { return .backup(try ChalkBackup(data: json)) }
        guard keys.hasWorkouts, keys.hasCustomExercises else { throw TransferError.unknownFile }
        return .history(try IronFile.read(json))
    }

    /// Just enough of a JSON file to tell whose it is.
    private struct Keys: Decodable {
        let format: String?
        let hasWorkouts: Bool
        let hasCustomExercises: Bool

        enum CodingKeys: String, CodingKey { case format, workouts, customExercises }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            format = try container.decodeIfPresent(String.self, forKey: .format)
            hasWorkouts = container.contains(.workouts)
            hasCustomExercises = container.contains(.customExercises)
        }
    }
}
