import Foundation

/// The contents of a `.chalkbackup` file, version 2.
///
/// The file is one JSON object in UTF-8:
/// - `format` is always `dev.bitforger.chalk.backup`, and `version` is a whole number.
/// - `createdAt` and every other date are seconds since 2001-01-01 00:00 UTC, at full precision.
/// - Weights are kilograms, distances meters, durations seconds.
/// - The arrays `workouts`, `routines`, `customExercises` and `exercisePreferences` use the property names
///   of the stored models. A missing key means the value is not set.
/// - Version 2 added the arrays `plans`, `avoidedExercises` and `steadinessAnswers`, named the same way.
///   Version 1 files have none of them and still open. `requestData` is Base64.
/// - A workout without `endedAt` was still in progress.
///
/// When the stored models gain a field, add it here as an optional so older files still open.
/// Raise `currentVersion` only when an older Chalk would lose something by opening the new file.
public struct ChalkBackup: Codable, Equatable, Sendable {
    public static let format = "dev.bitforger.chalk.backup"
    public static let currentVersion = 2
    public static let fileExtension = "chalkbackup"

    public private(set) var format = Self.format
    public private(set) var version = Self.currentVersion
    public var createdAt: Date
    public var workouts: [WorkoutRecord]
    public var routines: [RoutineRecord]
    public var customExercises: [CustomExerciseRecord]
    public var exercisePreferences: [PreferenceRecord]
    public var plans: [PlanRecord] = []
    public var avoidedExercises: [AvoidedRecord] = []
    public var steadinessAnswers: [SteadinessRecord] = []

    public struct WorkoutRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var title: String
        public var notes: String
        public var startedAt: Date
        public var endedAt: Date?
        public var routineID: UUID?
        public var importID: String?
        public var healthKitID: UUID?
        public var healthRecorderRaw: String
        public var exercises: [WorkoutExerciseRecord]
    }

    public struct WorkoutExerciseRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var exerciseID: String
        public var exerciseName: String
        public var sortIndex: Int
        public var supersetID: UUID?
        public var notes: String
        public var sets: [WorkoutSetRecord]
    }

    public struct WorkoutSetRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var sortIndex: Int
        public var kindRaw: String
        public var weightKilograms: Double?
        public var reps: Int?
        public var durationSeconds: Double?
        public var distanceMeters: Double?
        public var targetRepsLower: Int?
        public var targetRepsUpper: Int?
        public var rpe: Double?
        public var completedAt: Date?
    }

    public struct RoutineRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var notes: String
        public var sortIndex: Int
        public var createdAt: Date
        public var exercises: [RoutineExerciseRecord]
    }

    public struct RoutineExerciseRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var exerciseID: String
        public var exerciseName: String
        public var sortIndex: Int
        public var supersetID: UUID?
        public var notes: String
        public var sets: [RoutineSetRecord]
    }

    public struct RoutineSetRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var sortIndex: Int
        public var kindRaw: String
        public var weightKilograms: Double?
        public var targetRepsLower: Int?
        public var targetRepsUpper: Int?
        public var durationSeconds: Double?
        public var distanceMeters: Double?
    }

    public struct CustomExerciseRecord: Codable, Equatable, Sendable {
        public var exerciseID: String
        public var name: String
        public var instructions: String
        public var primaryMusclesRaw: [String]
        public var secondaryMusclesRaw: [String]
        public var equipmentRaw: String
        public var trackingRaw: String
        public var createdAt: Date
    }

    public struct PreferenceRecord: Codable, Equatable, Sendable {
        public var exerciseID: String
        public var isFavorite: Bool
        public var isHidden: Bool
        public var restSeconds: Double?
        public var note: String
        public var updatedAt: Date
    }

    public struct PlanRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var sortIndex: Int
        public var createdAt: Date
        public var routineIDStrings: [String]
        public var requestData: Data?
        public var sharedID: UUID
    }

    public struct AvoidedRecord: Codable, Equatable, Sendable {
        public var exerciseID: String
        public var createdAt: Date
    }

    public struct SteadinessRecord: Codable, Equatable, Sendable {
        public var workoutExerciseID: UUID
        public var isSteady: Bool
        public var answeredAt: Date
    }
}

// MARK: - Reading and writing

extension ChalkBackup {
    /// Written out so that the arrays added in version 2 may be missing. In an extension, to keep the
    /// memberwise initializer.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        format = try values.decode(String.self, forKey: .format)
        version = try values.decode(Int.self, forKey: .version)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        workouts = try values.decode([WorkoutRecord].self, forKey: .workouts)
        routines = try values.decode([RoutineRecord].self, forKey: .routines)
        customExercises = try values.decode([CustomExerciseRecord].self, forKey: .customExercises)
        exercisePreferences = try values.decode([PreferenceRecord].self, forKey: .exercisePreferences)
        plans = try values.decodeIfPresent([PlanRecord].self, forKey: .plans) ?? []
        avoidedExercises = try values.decodeIfPresent([AvoidedRecord].self, forKey: .avoidedExercises) ?? []
        steadinessAnswers = try values.decodeIfPresent([SteadinessRecord].self, forKey: .steadinessAnswers) ?? []
    }
}

extension ChalkBackup {
    private struct Header: Decodable {
        let format: String?
        let version: Int?
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .deferredToDate
        // JSON has no word for these. Without this, one bad number would make every backup fail.
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try encoder.encode(self)
    }

    /// Reads and checks the whole file. Throws a `TransferError` if anything is missing or unreadable.
    public init(data: Data) throws {
        guard !data.isEmpty else { throw TransferError.empty }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        guard let header = try? decoder.decode(Header.self, from: data) else { throw TransferError.damaged }
        guard header.format == Self.format else { throw TransferError.unknownFile }
        guard let version = header.version, version >= 1 else { throw TransferError.damaged }
        guard version <= Self.currentVersion else { throw TransferError.newerVersion(app: "Chalk") }
        do {
            self = try decoder.decode(ChalkBackup.self, from: data)
        } catch {
            throw TransferError.damaged
        }
    }
}

// MARK: - Summary and repair

extension ChalkBackup {
    public var isEmpty: Bool {
        workouts.isEmpty && routines.isEmpty && customExercises.isEmpty && exercisePreferences.isEmpty
            && plans.isEmpty && avoidedExercises.isEmpty && steadinessAnswers.isEmpty
    }

    public var hasWorkoutInProgress: Bool { workouts.contains { $0.endedAt == nil } }

    /// First and last workout.
    public var dateRange: ClosedRange<Date>? {
        guard let first = workouts.map(\.startedAt).min(), let last = workouts.map(\.startedAt).max() else { return nil }
        return first...last
    }

    /// The same contents made safe to store: every ID once, and at most one workout in progress.
    /// Exact copies are dropped. Different items that share an ID are all kept, under new IDs.
    func repaired(allowsActive: Bool = true) -> ChalkBackup {
        var result = self
        result.workouts = Self.unique(workouts, id: \.id)
        result.routines = Self.unique(routines, id: \.id)

        // Workouts refer to these by ID, so a second definition can't be given a new one.
        var customIDs: Set<String> = []
        result.customExercises = customExercises.filter { customIDs.insert($0.exerciseID).inserted }
        let newestFirst = exercisePreferences.sorted { $0.updatedAt > $1.updatedAt }
        var preferenceIDs: Set<String> = []
        result.exercisePreferences = newestFirst.filter { preferenceIDs.insert($0.exerciseID).inserted }

        result.plans = Self.unique(plans, id: \.id)
        var avoidedIDs: Set<String> = []
        result.avoidedExercises = avoidedExercises.filter { avoidedIDs.insert($0.exerciseID).inserted }
        let newestAnswers = steadinessAnswers.sorted { $0.answeredAt > $1.answeredAt }
        var answeredIDs: Set<UUID> = []
        result.steadinessAnswers = newestAnswers.filter { answeredIDs.insert($0.workoutExerciseID).inserted }

        let active = result.workouts.indices.filter { result.workouts[$0].endedAt == nil }
        let kept = allowsActive ? active.max { result.workouts[$0].startedAt < result.workouts[$1].startedAt } : nil
        for index in active where index != kept { result.workouts[index].finish() }
        return result
    }

    private static func unique<Record: Equatable>(
        _ records: [Record], id: WritableKeyPath<Record, UUID>
    ) -> [Record] {
        var seen: [UUID: [Record]] = [:]
        var result: [Record] = []
        for var record in records {
            let original = record
            let earlier = seen[record[keyPath: id], default: []]
            if earlier.contains(original) { continue }
            seen[original[keyPath: id], default: []].append(original)
            if !earlier.isEmpty { record[keyPath: id] = UUID() }
            result.append(record)
        }
        return result
    }
}

extension ChalkBackup.WorkoutRecord {
    /// Ends a workout that can't stay in progress, at its last completed set. Nothing is removed.
    mutating func finish() {
        let last = exercises.flatMap(\.sets).compactMap(\.completedAt).max()
        endedAt = max(startedAt, last ?? startedAt)
    }
}
