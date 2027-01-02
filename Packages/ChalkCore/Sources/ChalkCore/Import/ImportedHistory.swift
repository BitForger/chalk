import Foundation

public enum ImportSource: String, Sendable {
    case iron, strong, hevy, fitbod

    /// Product names, which are not translated.
    public var name: String {
        switch self {
        case .iron: "Iron"
        case .strong: "Strong"
        case .hevy: "Hevy"
        case .fitbod: "Fitbod"
        }
    }
}

/// Why a row of a CSV file was not imported.
public enum SkipReason: Sendable, CaseIterable {
    case restTimer, noValues, unreadableNumber, unreadableDate, noExercise, wrongColumnCount, repeated
}

/// Another app's data, read and checked but not stored.
public struct ImportedHistory: Equatable, Sendable {
    public let source: ImportSource
    public var workouts: [ImportedWorkout] = []
    public var routines: [ImportedRoutine] = []
    /// Every exercise the workouts and routines use, in order of first use.
    public var exercises: [ImportedExercise] = []
    /// Line numbers in the file of everything left out.
    public var skipped: [SkipReason: [Int]] = [:]
    /// The file has weights without saying in which unit. Ask before importing.
    public var needsWeightUnit = false
    public var needsDistanceUnit = false

    init(source: ImportSource) { self.source = source }
}

public struct ImportedWorkout: Equatable, Sendable {
    /// Stays the same each time the same workout is exported, so importing twice adds nothing.
    public var importID: String
    public var title: String
    public var notes: String
    public var startedAt: Date
    public var endedAt: Date
    public var routineID: UUID?
    public var entries: [ImportedEntry]
}

public struct ImportedRoutine: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var notes: String
    public var entries: [ImportedEntry]
}

/// One exercise within a workout or routine.
public struct ImportedEntry: Equatable, Sendable {
    /// Matches `ImportedExercise.id`.
    public var exerciseKey: String
    public var notes = ""
    public var supersetID: UUID?
    public var sets: [ImportedSet] = []
}

public struct ImportedSet: Equatable, Sendable {
    public var kind: SetKind = .working
    public var weightKilograms: Double?
    public var reps: Int?
    public var durationSeconds: Double?
    public var distanceMeters: Double?
    public var targetRepsLower: Int?
    public var targetRepsUpper: Int?
    public var rpe: Double?
}

public struct ImportedExercise: Identifiable, Equatable, Sendable {
    /// The name or ID the other app uses.
    public let id: String
    public var name: String
    /// The ID a new custom exercise gets.
    public var customID: String
    /// A catalog exercise known for certain to be the same.
    public var catalogID: String?
    /// Made by the user in the other app, so it is kept even when no workout uses it.
    public var isUserDefined = false
    public var primaryMuscles: [Muscle] = []
    public var secondaryMuscles: [Muscle] = []
    public var equipment: Equipment = .other
    public var instructions = ""
    /// Which numbers its sets hold.
    public var tracking: TrackingStyle = .weightAndReps
}

extension ImportedHistory {
    /// Works out from the sets which numbers each exercise records.
    mutating func detectTracking() {
        struct Tally { var reps = 0, timed = 0, weighted = 0, distance = 0 }
        var tallies: [String: Tally] = [:]
        for entry in workouts.flatMap(\.entries) {
            for set in entry.sets {
                var tally = tallies[entry.exerciseKey, default: Tally()]
                if set.reps != nil { tally.reps += 1 } else { tally.timed += 1 }
                if set.weightKilograms ?? 0 != 0 { tally.weighted += 1 }
                if set.distanceMeters != nil { tally.distance += 1 }
                tallies[entry.exerciseKey] = tally
            }
        }
        for index in exercises.indices {
            guard let tally = tallies[exercises[index].id] else { continue }
            exercises[index].tracking = if tally.timed > tally.reps {
                tally.distance > 0 ? .distanceAndDuration : .duration
            } else {
                tally.weighted > 0 ? .weightAndReps : .bodyweightReps
            }
        }
    }
}

extension ImportedExercise {
    /// Whether `definition` shows the numbers this exercise was logged with. Otherwise they would be hidden.
    public func fits(_ definition: ExerciseDefinition) -> Bool { definition.tracking.canShow(tracking) }
}

extension TrackingStyle {
    /// Whether an exercise with this style shows the numbers that sets of `other` hold.
    func canShow(_ other: TrackingStyle) -> Bool {
        switch (self, other) {
        case (.weightAndReps, .weightAndReps), (.weightAndReps, .bodyweightReps): true
        case (.bodyweightReps, .weightAndReps), (.bodyweightReps, .bodyweightReps): true
        case (.duration, .duration): true
        case (.distanceAndDuration, .duration), (.distanceAndDuration, .distanceAndDuration): true
        default: false
        }
    }
}
