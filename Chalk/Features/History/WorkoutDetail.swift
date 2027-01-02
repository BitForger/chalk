import ChalkCore
import Foundation

/// A finished workout as the detail screen shows it. Being a value, it stays valid while the screen
/// closes after the workout has been deleted.
struct WorkoutDetail: Equatable {
    struct Line: Equatable, Identifiable {
        let id: UUID
        /// Position among the sets that are not warm-ups. `nil` for a warm-up. See `numbered`.
        fileprivate(set) var number: Int?
        let kind: SetKind
        let rpe: Double?
        let values: SetValues
        let isCompleted: Bool
    }

    /// What stands for an exercise. Pictures of exercises are looked up in the user's own library, which must not
    /// be asked about an exercise that a training partner created.
    enum Picture: Equatable {
        case exercise(id: String)
        case muscle(Muscle?)
    }

    struct Exercise: Equatable, Identifiable {
        let id: UUID
        let picture: Picture
        let name: String
        let notes: String
        let style: TrackingStyle
        let sets: [Line]
    }

    /// One exercise, or the neighbouring exercises of a superset.
    struct Group: Equatable, Identifiable {
        var exercises: [Exercise]
        var id: UUID { exercises[0].id }
        var isSuperset: Bool { exercises.count > 1 }
    }

    let title: String
    let notes: String
    /// With the exercises, what decides the cover.
    let routineID: UUID?
    let startedAt: Date
    let endedAt: Date
    let duration: TimeInterval
    let volumeKilograms: Double
    let completedSetCount: Int
    let muscles: MuscleLoadSummary
    let groups: [Group]

    /// Those that can be on the cover.
    var exerciseIDs: [String] {
        groups.flatMap(\.exercises).compactMap { if case .exercise(let id) = $0.picture { id } else { nil } }
    }

    /// Puts neighbours with the same superset together.
    static func group(_ exercises: [(supersetID: UUID?, exercise: Exercise)]) -> [Group] {
        var groups: [Group] = []
        var previousSuperset: UUID?
        for (superset, exercise) in exercises {
            if let superset, superset == previousSuperset {
                groups[groups.count - 1].exercises.append(exercise)
            } else {
                groups.append(Group(exercises: [exercise]))
            }
            previousSuperset = superset
        }
        return groups
    }

    /// Readable plain text for sharing.
    func shareText(weightUnit: WeightUnit, distanceUnit: DistanceUnit) -> String {
        var summary = [String(localized: "Sets: \(completedSetCount)")]
        if duration.isKnownLength {
            summary.insert(String(localized: "Duration: \(duration.workoutLength)"), at: 0)
        }
        if volumeKilograms > 0 {
            summary.append(String(localized: "Volume: \(weightUnit.volume(fromKilograms: volumeKilograms))"))
        }
        var blocks = [[title, startedAt.formatted(date: .complete, time: .shortened), summary.joined(separator: " · ")]]
        if !notes.isEmpty { blocks.append([notes]) }
        for group in groups {
            for exercise in group.exercises {
                var lines = [group.isSuperset ? String(localized: "\(exercise.name) (superset)") : exercise.name]
                if !exercise.notes.isEmpty { lines.append(exercise.notes) }
                for set in exercise.sets where set.isCompleted {
                    let values = set.values.text(
                        style: exercise.style, weightUnit: weightUnit, distanceUnit: distanceUnit)
                    let label = set.number.map { "\($0.formatted())." } ?? "\(SetKind.warmUp.name):"
                    lines.append(([label, values] + (set.captions(records: []).map { "(\($0))" }.map { [$0] } ?? []))
                        .joined(separator: " "))
                }
                blocks.append(lines)
            }
        }
        return blocks.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }
}

extension WorkoutDetail {
    init(_ workout: Workout, library: ExerciseLibrary) {
        let exercises = workout.orderedExercises
        self.init(
            title: WorkoutTitle.text(
                title: workout.title, startedAt: workout.startedAt,
                primaryMuscles: exercises.flatMap { library.definition(for: $0).primaryMuscles }),
            notes: workout.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            routineID: workout.routineID,
            startedAt: workout.startedAt, endedAt: workout.endedAt ?? workout.startedAt,
            duration: workout.duration ?? 0,
            volumeKilograms: workout.totalVolumeKilograms,
            completedSetCount: workout.completedSets.count,
            // Only what was done, as in the numbers above the card. An imported workout can hold sets that were not.
            muscles: MuscleLoadSummary(exercises: exercises.map { exercise in
                (definition: library.definition(for: exercise),
                 sets: exercise.orderedSets.filter(\.isCompleted).map { (kind: $0.kind, isCompleted: true) })
            }),
            groups: Self.group(exercises.map {
                ($0.supersetID, Exercise($0, definition: library.definition(for: $0)))
            }))
    }
}

extension WorkoutDetail.Exercise {
    init(_ exercise: WorkoutExercise, definition: ExerciseDefinition) {
        let sets = WorkoutDetail.Line.numbered(exercise.orderedSets.map { set in
            WorkoutDetail.Line(
                id: set.id, kind: set.kind, rpe: set.rpe, values: SetValues(set), isCompleted: set.isCompleted)
        })
        self.init(
            id: exercise.id, picture: .exercise(id: exercise.exerciseID), name: definition.name,
            notes: exercise.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            style: SetValues.style(for: sets.map(\.values), preferred: definition.tracking), sets: sets)
    }
}

extension WorkoutDetail.Line {
    static func numbered(_ lines: [Self]) -> [Self] {
        var number = 0
        return lines.map { line in
            guard line.kind != .warmUp else { return line }
            number += 1
            var line = line
            line.number = number
            return line
        }
    }

    /// The small print of a set: its type if special, effort, and any records. `nil` when there is none.
    func captions(records: [RecordKind]) -> String? {
        var parts: [String] = []
        if kind == .drop || kind == .failure { parts.append(kind.name) }
        if let rpe { parts.append(String(localized: "RPE \(rpe.formatted(.number.precision(.fractionLength(0...1))))")) }
        parts += records.map(\.name)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
