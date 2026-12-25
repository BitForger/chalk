import Foundation

/// The contents of a `.chalkplan` file, version 1: one plan, to send to someone else.
///
/// The file is one JSON object in UTF-8. `format` is always `dev.bitforger.chalk.plan` and `version` is a
/// whole number. Durations are seconds and distances meters.
///
/// It holds only what the receiver needs to do the plan. There is deliberately no place in it for weights,
/// history, records, avoided exercises, exercise settings, dates or anything about the sender. Keep it so.
///
/// A received file is untrusted: everything is checked against the limits below before anything uses it.
/// Raise `currentVersion` only when an older Chalk would lose something by opening the new file.
public struct PlanFile: Codable, Equatable, Sendable {
    public static let format = "dev.bitforger.chalk.plan"
    public static let currentVersion = 1
    public static let fileExtension = "chalkplan"

    public private(set) var format = Self.format
    public private(set) var version = Self.currentVersion
    /// The plan's identity, so that receiving it again can be noticed.
    public var sharedID: UUID
    public var name: String
    public var request: PlanRequest?
    public var days: [Day]
    /// The exercises the sender made that the plan uses.
    public var customExercises: [CustomExercise]

    public struct Day: Codable, Equatable, Sendable {
        public var name: String
        public var notes: String
        public var exercises: [Exercise]

        public init(name: String, notes: String = "", exercises: [Exercise]) {
            self.name = name
            self.notes = notes
            self.exercises = exercises
        }
    }

    public struct Exercise: Codable, Equatable, Sendable {
        public var exerciseID: String
        public var name: String
        /// Neighbours with the same number form a superset.
        public var superset: Int?
        public var notes: String
        public var sets: [PlanSet]

        public init(exerciseID: String, name: String, superset: Int? = nil, notes: String = "", sets: [PlanSet]) {
            self.exerciseID = exerciseID
            self.name = name
            self.superset = superset
            self.notes = notes
            self.sets = sets
        }
    }

    /// A target. There is no weight on purpose.
    public struct PlanSet: Codable, Equatable, Sendable {
        public var kind: String
        public var repsLower: Int?
        public var repsUpper: Int?
        public var durationSeconds: Double?
        public var distanceMeters: Double?

        public init(
            kind: String = SetKind.working.rawValue, repsLower: Int? = nil, repsUpper: Int? = nil,
            durationSeconds: Double? = nil, distanceMeters: Double? = nil
        ) {
            self.kind = kind
            self.repsLower = repsLower
            self.repsUpper = repsUpper
            self.durationSeconds = durationSeconds
            self.distanceMeters = distanceMeters
        }
    }

    public struct CustomExercise: Codable, Equatable, Sendable {
        public var exerciseID: String
        public var name: String
        public var instructions: String
        public var primaryMuscles: [String]
        public var secondaryMuscles: [String]
        public var equipment: String
        public var tracking: String

        public init(
            exerciseID: String, name: String, instructions: String = "", primaryMuscles: [String] = [],
            secondaryMuscles: [String] = [], equipment: String, tracking: String
        ) {
            self.exerciseID = exerciseID
            self.name = name
            self.instructions = instructions
            self.primaryMuscles = primaryMuscles
            self.secondaryMuscles = secondaryMuscles
            self.equipment = equipment
            self.tracking = tracking
        }
    }

    public init(
        sharedID: UUID, name: String, request: PlanRequest?, days: [Day], customExercises: [CustomExercise] = []
    ) {
        self.sharedID = sharedID
        self.name = name
        self.request = request
        self.days = days
        self.customExercises = customExercises
    }
}

// MARK: - Limits

extension PlanFile {
    /// Far above any real plan, and low enough that a hostile file cannot stall or fill the device.
    public enum Limit {
        public static let bytes = 1_000_000
        public static let days = 30
        public static let exercisesPerDay = 50
        public static let setsPerExercise = 50
        public static let customExercises = 200
        /// Text lengths, in Unicode scalars.
        public static let name = 200
        public static let notes = 4_000
        public static let identifier = 200
        public static let reps = 9_999
        public static let durationSeconds = 1_000_000.0
        public static let distanceMeters = 10_000_000.0
    }

    /// Text cut to a length the reader accepts.
    static func clipped(_ text: String, to length: Int) -> String {
        guard text.unicodeScalars.count > length else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.prefix(length)))
    }

    /// Whether every count, text and number is within the limits.
    private var isWithinLimits: Bool {
        func fits(_ text: String, _ length: Int) -> Bool { text.unicodeScalars.count <= length }
        func fits(_ number: Double?, _ maximum: Double) -> Bool {
            number.map { $0.isFinite && $0 >= 0 && $0 <= maximum } ?? true
        }
        func fits(_ count: Int?) -> Bool { count.map { (0...Limit.reps).contains($0) } ?? true }

        return fits(name, Limit.name)
            && days.count <= Limit.days && customExercises.count <= Limit.customExercises
            && days.allSatisfy { day in
                fits(day.name, Limit.name) && fits(day.notes, Limit.notes)
                    && day.exercises.count <= Limit.exercisesPerDay
                    && day.exercises.allSatisfy { exercise in
                        fits(exercise.exerciseID, Limit.identifier) && fits(exercise.name, Limit.name)
                            && fits(exercise.notes, Limit.notes) && exercise.sets.count <= Limit.setsPerExercise
                            && exercise.sets.allSatisfy { set in
                                fits(set.kind, Limit.identifier) && fits(set.repsLower) && fits(set.repsUpper)
                                    && fits(set.durationSeconds, Limit.durationSeconds)
                                    && fits(set.distanceMeters, Limit.distanceMeters)
                            }
                    }
            }
            && customExercises.allSatisfy { custom in
                fits(custom.exerciseID, Limit.identifier) && fits(custom.name, Limit.name)
                    && fits(custom.instructions, Limit.notes)
                    && custom.primaryMuscles.count <= Muscle.allCases.count
                    && custom.secondaryMuscles.count <= Muscle.allCases.count
                    && (custom.primaryMuscles + custom.secondaryMuscles + [custom.equipment, custom.tracking])
                        .allSatisfy { fits($0, Limit.identifier) }
            }
    }

    /// Whether the contents make sense as a plan.
    private var isComplete: Bool {
        days.contains { !$0.exercises.isEmpty }
            && days.allSatisfy { $0.exercises.allSatisfy { !$0.exerciseID.isEmpty } }
            // A made exercise must never take the place of a built-in one.
            && customExercises.allSatisfy { $0.exerciseID.hasPrefix("custom.") && !$0.name.isEmpty }
    }
}

// MARK: - Reading and writing

extension PlanFile {
    private enum CodingKeys: String, CodingKey {
        case format, version, sharedID, name, request, days, customExercises
    }

    /// Written out so that answers this version can't read cost only the answers, not the plan.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        format = try values.decode(String.self, forKey: .format)
        version = try values.decode(Int.self, forKey: .version)
        sharedID = try values.decode(UUID.self, forKey: .sharedID)
        name = try values.decode(String.self, forKey: .name)
        request = (try? values.decode(PlanRequest.self, forKey: .request)).flatMap(Self.sensible)
        days = try values.decode([Day].self, forKey: .days)
        customExercises = try values.decode([CustomExercise].self, forKey: .customExercises)
    }

    /// Answers that make no sense cost only the answers.
    private static func sensible(_ request: PlanRequest) -> PlanRequest? {
        (1...7).contains(request.daysPerWeek) && (1...600).contains(request.minutesPerWorkout) ? request : nil
    }

    private struct Header: Decodable {
        let format: String?
        let version: Int?
    }

    /// Whether the data says it is a plan, whatever the file is called. It may still be damaged or newer.
    public static func isPlan(_ data: Data) -> Bool {
        data.count <= Limit.bytes && (try? JSONDecoder().decode(Header.self, from: data))?.format == format
    }

    /// Throws `TransferError.planTooLarge` rather than write a file that could not be opened.
    public func encoded() throws -> Data {
        guard isWithinLimits else { throw TransferError.planTooLarge }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Limit.bytes else { throw TransferError.planTooLarge }
        return data
    }

    /// Reads and checks the whole file. Throws a `TransferError` for anything it can't trust.
    public init(data: Data) throws {
        guard !data.isEmpty else { throw TransferError.empty }
        guard data.count <= Limit.bytes else { throw TransferError.planTooLarge }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw TransferError.damaged }
        guard header.format == Self.format else { throw TransferError.unknownFile }
        guard let version = header.version, version >= 1 else { throw TransferError.damaged }
        guard version <= Self.currentVersion else { throw TransferError.newerPlan }
        do {
            self = try decoder.decode(PlanFile.self, from: data)
        } catch {
            throw TransferError.damaged
        }
        try check()
    }

    /// For a plan read from something other than a plan file's JSON: the same checks as `init(data:)`.
    public func checked() throws -> PlanFile {
        var file = self
        try file.check()
        return file
    }

    private mutating func check() throws {
        request = request.flatMap(Self.sensible)
        guard isWithinLimits else { throw TransferError.planTooLarge }
        guard isComplete else { throw TransferError.damaged }
        var seen: Set<String> = []
        customExercises = customExercises.filter { seen.insert($0.exerciseID).inserted }
    }
}

// MARK: - Summary

extension PlanFile {
    /// Whether text the user wrote travels with the plan, so they can be told.
    public var hasNotes: Bool {
        days.contains { !$0.notes.isEmpty || $0.exercises.contains { !$0.notes.isEmpty } }
            || customExercises.contains { !$0.instructions.isEmpty }
    }

    /// A name for the file, made from the plan's. Safe on any file system.
    public static func fileName(for planName: String) -> String {
        fileName(for: planName, extension: fileExtension)
    }

    /// The same for another way of writing a plan.
    public static func fileName(for planName: String, extension fileExtension: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters).union(.newlines)
        var base = planName.components(separatedBy: unsafe).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
        // File systems limit names by bytes.
        while base.utf8.count > 100 { base.removeLast() }
        base = base.trimmingCharacters(in: .whitespaces)
        if base.isEmpty { base = String(localized: "Workout Plan", bundle: .module) }
        return "\(base).\(fileExtension)"
    }
}
